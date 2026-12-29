import CoreGraphics
import Foundation
import Metal
import simd

/// Everything that talks to the graphics chip. There is one for the whole app.
final class InkEngine {
    struct Trouble: Error, CustomStringConvertible { let description: String }

    static let doseFormat = MTLPixelFormat.rgba16Float
    static let trialFormat = MTLPixelFormat.r16Float
    static let screenFormat = MTLPixelFormat.bgra8Unorm_srgb
    /// No pigment at all. (Metal's own idea of empty has the last channel full, and that one is yellow here.)
    private static let empty = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

    let device: MTLDevice
    let queue: MTLCommandQueue
    let library: MTLLibrary
    let paper: MTLTexture
    /// A picture of nothing, for when there is no line under the hand.
    let nothing: MTLTexture

    private let mark: MTLRenderPipelineState
    private let rub: MTLRenderPipelineState
    private let wipe: MTLRenderPipelineState
    private let trialMark: MTLRenderPipelineState
    private let trialRub: MTLRenderPipelineState
    private let page: MTLRenderPipelineState
    private let turn: MTLRenderPipelineState

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice(), paper file: URL) throws {
        guard let device, let queue = device.makeCommandQueue() else { throw Trouble(description: "This device has no Metal.") }
        self.device = device
        self.queue = queue
        queue.label = "Ink"
        library = try device.makeLibrary(source: inkShaders, options: nil)
        let library = library

        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat,
                      _ blend: ((MTLRenderPipelineColorAttachmentDescriptor) -> Void)? = nil) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = fragment
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            let target = d.colorAttachments[0]!
            target.pixelFormat = format
            if let blend {
                target.isBlendingEnabled = true
                blend(target)
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        // Another layer covers part of what was still free: new = old + layer × (1 − old), for each pigment by itself.
        func layer(_ t: MTLRenderPipelineColorAttachmentDescriptor) {
            (t.sourceRGBBlendFactor, t.destinationRGBBlendFactor) = (.one, .oneMinusSourceColor)
            (t.sourceAlphaBlendFactor, t.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha)
        }
        // The eraser leaves a share of what was there.
        func share(_ t: MTLRenderPipelineColorAttachmentDescriptor) {
            (t.sourceRGBBlendFactor, t.destinationRGBBlendFactor) = (.zero, .oneMinusSourceColor)
            (t.sourceAlphaBlendFactor, t.destinationAlphaBlendFactor) = (.zero, .oneMinusSourceAlpha)
        }
        mark = try pipeline("markVertex", "markFragment", Self.doseFormat, layer)
        rub = try pipeline("markVertex", "rubFragment", Self.doseFormat, share)
        wipe = try pipeline("plainVertex", "clearFragment", Self.doseFormat)
        trialMark = try pipeline("markVertex", "trialFragment", Self.trialFormat, layer)
        trialRub = try pipeline("markVertex", "rubFragment", Self.trialFormat, layer)
        page = try pipeline("pageVertex", "pageFragment", Self.screenFormat)
        turn = try pipeline("pageVertex", "turnFragment", Self.screenFormat)

        paper = try Self.loadPaper(file, device, queue)
        nothing = try Self.texture(device, Self.trialFormat, 1, 1, "Nothing")
        try Self.clear(nothing, queue)
    }

    // MARK: Pictures

    static func texture(_ device: MTLDevice, _ format: MTLPixelFormat, _ width: Int, _ height: Int, _ name: String,
                        shared: Bool = false) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(width, 1), height: max(height, 1), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = shared ? .shared : .private
        guard let t = device.makeTexture(descriptor: d) else { throw Trouble(description: "No memory for a picture of \(width) × \(height).") }
        t.label = name
        return t
    }

    static func clear(_ texture: MTLTexture, _ queue: MTLCommandQueue) throws {
        guard let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = Self.empty
        pass.colorAttachments[0].storeAction = .store
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.commit()
    }

    private static func loadPaper(_ file: URL, _ device: MTLDevice, _ queue: MTLCommandQueue) throws -> MTLTexture {
        let dots = try (Data(contentsOf: file) as NSData).decompressed(using: .zlib)
        let side = 1024
        guard dots.length == side * side * 4 else { throw Trouble(description: "The paper is damaged.") }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d), let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else {
            throw Trouble(description: "No memory for the paper.")
        }
        t.label = "Paper"
        t.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: dots.bytes, bytesPerRow: side * 4)
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        buffer.commit()
        return t
    }

    // MARK: Laying down pigment

    /// Some dabs in a buffer, all made with the same kind of tool.
    struct Run {
        var buffer: MTLBuffer
        var range: Range<Int>
        var erases: Bool
    }

    private struct Place {
        var scale: SIMD2<Float>
        var offset: SIMD2<Float>
        var dot: Float
        var pad: Float = 0

        /// Page points to clip space, for a picture that shows `box` of the page.
        init(_ box: Box, scale dots: Float) {
            let size = box.high - box.low
            scale = SIMD2(2, -2) / size
            offset = SIMD2(-1, 1) - box.low * scale
            dot = 1 / dots
        }
    }

    /// Draws the runs into a sheet, in their order. With `within`, only that part of the page is wiped and drawn anew;
    /// with `fresh`, the whole sheet is.
    func draw(_ runs: [Run], into sheet: DoseSheet, within: Box? = nil, fresh: Bool = false, _ commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = sheet.texture
        pass.colorAttachments[0].loadAction = fresh ? .clear : .load
        pass.colorAttachments[0].clearColor = Self.empty
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        encoder.label = "Dose"
        if let within {
            guard let part = sheet.dots(of: within) else { return }
            encoder.setScissorRect(part)
            encoder.setRenderPipelineState(wipe)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        draw(runs, Place(sheet.box, scale: sheet.scale), mark, rub, encoder)
    }

    /// Draws the uncertain end of the line under the hand into the trial layer, which lies over the whole screen.
    /// `corner` and `scale` say where the page's corner is on the screen, in dots, and how many dots a point has.
    func drawTrial(_ run: Run, into trial: MTLTexture, corner: SIMD2<Float>, scale: Float, _ commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = trial
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = Self.empty
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        encoder.label = "Trial"
        let low = -corner / scale
        let box = Box(low: low, high: low + SIMD2(Float(trial.width), Float(trial.height)) / scale)
        draw([run], Place(box, scale: scale), trialMark, trialRub, encoder)
    }

    private func draw(_ runs: [Run], _ place: Place, _ mark: MTLRenderPipelineState, _ rub: MTLRenderPipelineState,
                      _ encoder: MTLRenderCommandEncoder) {
        var place = place
        encoder.setVertexBytes(&place, length: MemoryLayout<Place>.stride, index: 1)
        var erasing: Bool?
        for run in runs where !run.range.isEmpty {
            if erasing != run.erases {
                encoder.setRenderPipelineState(run.erases ? rub : mark)
                erasing = run.erases
            }
            encoder.setVertexBuffer(run.buffer, offset: run.range.lowerBound * MemoryLayout<Dab>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: run.range.count)
        }
    }

    // MARK: Showing a page

    /// How a page lies on the screen. The layout is shared with the shader (`Shot` in InkShaders.swift).
    struct Shot {
        var origin: SIMD2<Float> = .zero
        var scale: Float = 2
        var trial: Float = 0
        fileprivate var doseScale: SIMD2<Float> = .one
        fileprivate var doseOffset: SIMD2<Float> = .zero
        fileprivate var trialScale: SIMD2<Float> = .one
        fileprivate var trialOffset: SIMD2<Float> = .zero
        fileprivate var footScale: SIMD2<Float> = .zero
        fileprivate var footOffset: SIMD2<Float> = .zero

        init(origin: SIMD2<Float> = .zero, scale: Float) {
            self.origin = origin
            self.scale = scale
        }

        fileprivate mutating func use(_ sheet: DoseSheet, _ foot: Foot?) {
            doseScale = 1 / (sheet.box.high - sheet.box.low)
            doseOffset = -sheet.box.low * doseScale
            guard let foot else { return }
            footScale = 1 / (foot.box.high - foot.box.low)
            footOffset = -foot.box.low * footScale
        }
    }

    /// A round bar over which a page is rolled while it is turned. The layout is shared with the shader.
    struct Turn {
        var along: SIMD2<Float> = [1, 0]
        var at: Float
        var radius: Float
    }

    func show(_ sheet: DoseSheet, _ foot: Foot?, look: Look, shot: Shot, trial: MTLTexture? = nil, on screen: MTLTexture, _ commands: MTLCommandBuffer) {
        fill(screen, commands, "Page") { encoder in
            var look = look, shot = shot
            shot.use(sheet, foot)
            if let trial { shot.trialScale = 1 / SIMD2(Float(trial.width), Float(trial.height)) }
            encoder.setRenderPipelineState(page)
            encoder.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            encoder.setFragmentBytes(&shot, length: MemoryLayout<Shot>.stride, index: 1)
            encoder.setFragmentTextures([paper, sheet.texture, foot?.texture ?? nothing, trial ?? nothing], range: 0 ..< 4)
        }
    }

    /// One page being turned over another.
    func show(_ over: Leaf, _ overShot: Shot, turning turn: Turn, above under: Leaf, _ underShot: Shot, look: Look,
              on screen: MTLTexture, _ commands: MTLCommandBuffer) {
        fill(screen, commands, "Turn") { encoder in
            var look = look, over_ = overShot, under_ = underShot, turn = turn
            over_.use(over.sheet, over.foot)
            under_.use(under.sheet, under.foot)
            encoder.setRenderPipelineState(self.turn)
            encoder.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            encoder.setFragmentBytes(&under_, length: MemoryLayout<Shot>.stride, index: 1)
            encoder.setFragmentBytes(&over_, length: MemoryLayout<Shot>.stride, index: 2)
            encoder.setFragmentBytes(&turn, length: MemoryLayout<Turn>.stride, index: 3)
            encoder.setFragmentTextures([paper, under.sheet.texture, under.foot?.texture ?? nothing, nothing,
                                         over.sheet.texture, over.foot?.texture ?? nothing], range: 0 ..< 6)
        }
    }

    private func fill(_ screen: MTLTexture, _ commands: MTLCommandBuffer, _ name: String, _ set: (MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = screen
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = name
        set(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// A page as an ordinary picture, for sharing and for the small pictures in the overview.
    func picture(_ leaf: Leaf, look: Look, scale: Float) -> CGImage? {
        let width = Int((look.page.x * scale).rounded()), height = Int((look.page.y * scale).rounded())
        guard let texture = try? Self.texture(device, Self.screenFormat, width, height, "Picture", shared: true),
              let commands = queue.makeCommandBuffer() else { return nil }
        var look = look
        look.corner = 0
        show(leaf.sheet, leaf.foot, look: look, shot: Shot(scale: scale), on: texture, commands)
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        let row = width * 4
        var bytes = Data(count: row * height)
        bytes.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: bytes as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space,
                       bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// How much of each pigment lies on a page, or on a part of it: a picture with `scale` dots to the point.
final class DoseSheet {
    let texture: MTLTexture
    let box: Box
    let scale: Float

    init(_ engine: InkEngine, box: Box, scale: Float) throws {
        let size = (box.high - box.low) * scale
        let width = Int(size.x.rounded(.up)), height = Int(size.y.rounded(.up))
        texture = try InkEngine.texture(engine.device, InkEngine.doseFormat, width, height, "Dose")
        self.scale = scale
        // A picture has whole dots, so the box may grow by a part of one.
        self.box = Box(low: box.low, high: box.low + SIMD2(Float(width), Float(height)) / scale)
    }

    /// The dots that show this part of the page, or nil if it lies outside.
    func dots(of part: Box) -> MTLScissorRect? {
        let low = simd_max((part.low - box.low) * scale - 1, .zero).rounded(.down)
        let high = simd_min((part.high - box.low) * scale + 1, SIMD2(Float(texture.width), Float(texture.height))).rounded(.up)
        guard low.x < high.x, low.y < high.y else { return nil }
        return MTLScissorRect(x: Int(low.x), y: Int(low.y), width: Int(high.x - low.x), height: Int(high.y - low.y))
    }
}

/// The dabs of all lines on a page, ready for the graphics chip. New ones go to the end; nothing that was handed out is
/// ever written over, because the chip may still be reading it.
final class DabPile {
    private let device: MTLDevice
    private(set) var buffer: MTLBuffer
    private(set) var count = 0

    init(_ device: MTLDevice, room: Int = 16384) {
        self.device = device
        buffer = device.makeBuffer(length: room * MemoryLayout<Dab>.stride, options: .storageModeShared)!
    }

    @discardableResult
    func add(_ dabs: [Dab]) -> Range<Int> {
        let stride = MemoryLayout<Dab>.stride
        let end = count + dabs.count
        if end * stride > buffer.length {
            let larger = device.makeBuffer(length: max(end * stride, buffer.length * 2), options: .storageModeShared)!
            larger.contents().copyMemory(from: buffer.contents(), byteCount: count * stride)
            buffer = larger
        }
        dabs.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress { (buffer.contents() + count * stride).copyMemory(from: base, byteCount: bytes.count) }
        }
        defer { count = end }
        return count ..< end
    }
}
