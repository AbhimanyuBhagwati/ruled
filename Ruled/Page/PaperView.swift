import Metal
import QuartzCore
import UIKit
import simd

/// The picture of the page. It draws only when something has changed, and while the Pencil is down it draws as late as
/// possible before each refresh of the screen, so that the line is where the tip is.
final class PaperView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }

    let engine: InkEngine
    var look: Look { didSet { needsPicture() } }
    /// Where the corner of the page lies in this view, and how large a point of the page is in points of the screen.
    var corner = CGPoint.zero { didSet { if corner != oldValue { needsPicture() } } }
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { needsPicture() } } }

    private(set) var leaf: Leaf?
    /// The part of the page on the screen, sharp at the present size. Only when it is held closer than it fits.
    private var near: DoseSheet?
    private var trial: MTLTexture?
    private var line: LiveLine?
    /// Dabs that belong to the page but are not in its picture yet.
    private var fresh: [InkEngine.Run] = []
    /// The part of the picture that has to be made anew.
    private var stale: Box?
    private var turning: Turning?
    private var pacer: Pacer!
    private var wanted = false
    private var lastMoment: TimeInterval = 0

    init(engine: InkEngine, look: Look) {
        self.engine = engine
        self.look = look
        super.init(frame: .zero)
        isOpaque = true
        isUserInteractionEnabled = false
        metal.device = engine.device
        metal.pixelFormat = InkEngine.screenFormat
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.isOpaque = true
        pacer = Pacer(for: self, metal) { [weak self] moment in self?.draw(for: moment) ?? false }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Dots of the screen to the point.
    var dots: CGFloat { window?.screen.scale ?? max(traitCollection.displayScale, 1) }

    override func layoutSubviews() {
        super.layoutSubviews()
        metal.contentsScale = dots
        let size = CGSize(width: (bounds.width * dots).rounded(), height: (bounds.height * dots).rounded())
        guard size.width > 0, size.height > 0, size != metal.drawableSize || trial == nil else { return }
        metal.drawableSize = size
        trial = try? InkEngine.texture(engine.device, InkEngine.trialFormat, Int(size.width), Int(size.height), "Trial")
        near = nil
        needsPicture()
    }

    func needsPicture() {
        wanted = true
        pacer?.wake()
    }

    // MARK: The page

    func show(_ leaf: Leaf) {
        self.leaf = leaf
        line = nil
        fresh = []
        stale = nil
        near = nil
        needsPicture()
    }

    /// Part of the page has changed and has to be drawn anew.
    func redraw(_ box: Box) {
        var all = stale ?? .empty
        all.add(box)
        stale = all
        needsPicture()
    }

    /// The part of the page that is on the screen, in points of the page.
    private var visible: Box {
        let low = SIMD2(Float(-corner.x / zoom), Float(-corner.y / zoom))
        return Box(low: low, high: low + SIMD2(Float(bounds.width / zoom), Float(bounds.height / zoom)))
    }

    private func covers(_ sheet: DoseSheet, _ part: Box) -> Bool {
        sheet.box.low.x <= part.low.x + 0.01 && sheet.box.low.y <= part.low.y + 0.01
            && sheet.box.high.x >= part.high.x - 0.01 && sheet.box.high.y >= part.high.y - 0.01
    }

    /// Draws the visible part of the page sharply when it is held closer than the picture of the whole page allows.
    /// Called when the page has come to rest.
    func sharpen() {
        guard let leaf, turning == nil else { return }
        let scale = Float(zoom * dots), page = leaf.page
        guard scale > leaf.sheet.scale * 1.04 else {
            if near != nil { near = nil; needsPicture() }
            return
        }
        let seen = visible.cut(to: page.whole)
        guard !seen.isEmpty else { return }
        if let near, abs(near.scale - scale) < 0.001, covers(near, seen) { return }
        let part = visible.grown(by: 90 / Float(zoom)).cut(to: page.whole)
        guard let sheet = try? DoseSheet(engine, box: part, scale: scale), let commands = engine.queue.makeCommandBuffer() else { return }
        engine.draw(page.runs(in: part), into: sheet, fresh: true, commands)
        commands.commit()
        near = sheet
        needsPicture()
    }

    // MARK: The line under the hand

    var isDrawing: Bool { line != nil }

    func beginLine(_ tool: Tool, _ grade: Grade, at time: TimeInterval) {
        guard let leaf else { return }
        endLine()
        finishTurn()
        leaf.page.beginLine(tool)
        line = LiveLine(tool: tool, grade: grade, at: time)
        Gauge.nextLine()
        if Gauge.on { pacer.goesAlone = Gauge.goesAlone }
        pacer.hurry(true)
        needsPicture()
    }

    func extendLine(_ reports: [Report], expecting next: [Report]) {
        line?.add(reports, expecting: next)
        Gauge.heard(reports, expecting: next)
        needsPicture()
    }

    func correct(_ key: Int, _ edit: (inout Node) -> Void) {
        line?.correct(key, edit)
        needsPicture()
    }

    /// Finishes the line and gives it to the page.
    @discardableResult
    func endLine() -> Stroke? {
        guard var line, let leaf else { return nil }
        if let run = leaf.page.extendLine(line.finish()) { fresh.append(run) }
        self.line = nil
        let stroke = line.stroke
        leaf.page.endLine(stroke)
        pacer.hurry(false)
        needsPicture()
        return stroke
    }

    /// The line was a mistake.
    func dropLine() {
        guard line != nil, let leaf else { return }
        line = nil
        fresh = []
        if let box = leaf.page.dropLine() { redraw(box) }
        pacer.hurry(false)
        needsPicture()
    }

    // MARK: Turning a page

    /// A page on its way over another. It rolls up over a round bar that is moved across.
    private struct Turning {
        let over: Leaf, under: Leaf
        let overCorner: CGPoint, underCorner: CGPoint
        /// Where the hand took hold of it; the sheet lifts there first.
        let grip: CGFloat
        var bar: Spring
        var let_go = false
        var done: (() -> Void)?
    }

    static let barRadius: CGFloat = 54

    var isTurning: Bool { turning != nil }

    func beginTurn(_ over: Leaf, at overCorner: CGPoint, above under: Leaf, at underCorner: CGPoint, grip: CGFloat, bar: CGFloat) {
        finishTurn()
        turning = Turning(over: over, under: under, overCorner: overCorner, underCorner: underCorner, grip: grip,
                          bar: Spring(value: bar, aim: bar, quickness: 10))
        needsPicture()
    }

    func moveTurn(to bar: CGFloat) {
        turning?.bar.value = bar
        turning?.bar.aim = bar
        needsPicture()
    }

    /// Lets the page go. It moves on by itself, and `done` is called when it lies.
    func endTurn(at aim: CGFloat, speed: CGFloat, _ done: @escaping () -> Void) {
        turning?.bar.aim = aim
        turning?.bar.speed = speed
        turning?.let_go = true
        turning?.done = done
        needsPicture()
    }

    /// The page lies at once.
    func finishTurn() {
        guard let t = turning else { return }
        turning = nil
        t.done?()
        needsPicture()
    }

    private func turn(_ t: Turning) -> (InkEngine.Turn, over: InkEngine.Shot, under: InkEngine.Shot) {
        let width = CGFloat(t.over.page.size.x) * zoom, right = t.overCorner.x + width
        // Tilted while it is young, straight at the end.
        let way = min(max((right - t.bar.value) / max(width, 1), 0), 1)
        let tilt = (t.grip - bounds.midY) / max(bounds.height, 1) * 0.30 * (1 - way) * min(way * 12, 1)
        let along = SIMD2(Float(cos(tilt)), Float(sin(tilt)))
        let hold = SIMD2(Float(t.bar.value * dots), Float(t.grip * dots))
        let radius = Self.barRadius * (0.25 + 0.75 * min(way * 6, 1))
        func shot(_ c: CGPoint) -> InkEngine.Shot { .init(origin: SIMD2(Float(c.x * dots), Float(c.y * dots)), scale: Float(zoom * dots)) }
        return (.init(along: along, at: simd_dot(hold, along), radius: Float(radius * dots)), shot(t.overCorner), shot(t.underCorner))
    }

    // MARK: Drawing

    /// Draws the picture that will be seen at `moment`, if one is wanted, and says whether another has to follow.
    private func draw(for moment: TimeInterval) -> Bool {
        guard wanted, let leaf, metal.drawableSize.width > 0, window != nil else { return false }
        let start = CACurrentMediaTime()
        let passed = min(max(moment - lastMoment, 0), 1.0 / 30)
        lastMoment = moment
        guard let drawable = metal.nextDrawable(), let commands = engine.queue.makeCommandBuffer() else { return true }
        wanted = false

        if var t = turning {
            if t.let_go { t.bar.step(passed) }
            turning = t
            let (roll, over, under) = turn(t)
            engine.show(t.over, over, turning: roll, above: t.under, under, look: look, on: drawable.texture, commands)
            send(commands, drawable, start, moment)
            guard t.let_go else { return false }
            wanted = true
            if t.bar.rests(within: 2) { DispatchQueue.main.async { [weak self] in self?.finishTurn() } }
            return true
        }

        if var live = line {
            if let run = leaf.page.extendLine(live.settle(now: CACurrentMediaTime())) { fresh.append(run) }
            line = live
        }
        for sheet in [leaf.sheet, near].compactMap({ $0 }) {
            if let stale { engine.draw(leaf.page.runs(in: stale.grown(by: 2)), into: sheet, within: stale, commands) }
            if !fresh.isEmpty { engine.draw(fresh, into: sheet, commands) }
        }
        stale = nil
        fresh = []

        var shot = InkEngine.Shot(origin: SIMD2(Float(corner.x * dots), Float(corner.y * dots)), scale: Float(zoom * dots))
        var layer: MTLTexture?
        if let line, let trial {
            let dabs = line.tail(at: moment)
            if !dabs.isEmpty, let buffer = tails.next(dabs) {
                engine.drawTrial(.init(buffer: buffer, range: 0 ..< dabs.count, erases: line.tool.isEraser), into: trial, corner: shot.origin, scale: shot.scale, commands)
                shot.trial = Float(line.tool.rawValue) + 1
                layer = trial
            }
        }
        let sharp = near.flatMap { covers($0, visible.cut(to: leaf.page.whole)) ? $0 : nil }
        engine.show(sharp ?? leaf.sheet, leaf.foot, look: look, shot: shot, trial: layer, on: drawable.texture, commands)
        send(commands, drawable, start, moment)
        if line != nil { wanted = true }
        return wanted
    }

    private func send(_ commands: MTLCommandBuffer, _ drawable: CAMetalDrawable, _ start: TimeInterval, _ moment: TimeInterval) {
        #if !targetEnvironment(simulator)
        measure(drawable, start, moment)
        #endif
        if metal.presentsWithTransaction {
            commands.commit()
            commands.waitUntilScheduled()
            drawable.present()
        } else {
            commands.present(drawable)
            commands.commit()
        }
    }

    #if !targetEnvironment(simulator)
    private static var started = false

    private func measure(_ drawable: CAMetalDrawable, _ start: TimeInterval, _ moment: TimeInterval) {
        guard Gauge.on else { return }
        if let line, line.newest > 0 {
            let shown = Gauge.picture(touch: line.newest, start: start, promised: moment, alone: !metal.presentsWithTransaction)
            drawable.addPresentedHandler { shown($0.presentedTime) }
        } else if !Self.started {
            Self.started = true
            let drawn = Gauge.age, now = CACurrentMediaTime()
            drawable.addPresentedHandler { d in Gauge.tell("S first picture drawn after \(drawn) ms, seen \(d.presentedTime > 0 ? "after \(drawn + Int((d.presentedTime - now) * 1000)) ms" : "at a time the system does not say")") }
        }
    }
    #endif

    private lazy var tails = Tails(engine.device)

    /// A few buffers that take turns, because the graphics chip may still be reading the last one.
    private final class Tails {
        private let device: MTLDevice
        private var buffers: [MTLBuffer] = []
        private var turn = 0

        init(_ device: MTLDevice) { self.device = device }

        func next(_ dabs: [Dab]) -> MTLBuffer? {
            let bytes = dabs.count * MemoryLayout<Dab>.stride
            turn = (turn + 1) % 5
            if turn >= buffers.count || buffers[turn].length < bytes {
                guard let b = device.makeBuffer(length: max(bytes * 2, 65536), options: .storageModeShared) else { return nil }
                if turn < buffers.count { buffers[turn] = b } else { buffers.append(b); turn = buffers.count - 1 }
            }
            dabs.withUnsafeBytes { buffers[turn].contents().copyMemory(from: $0.baseAddress!, byteCount: bytes) }
            return buffers[turn]
        }
    }
}
