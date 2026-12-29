import CoreText
import Foundation
import Metal
import simd

/// A page ready to be shown: its lines, the picture of its pigment, and what is printed at its foot.
final class Leaf {
    let page: InkPage
    let sheet: DoseSheet
    let foot: Foot?

    /// `scale` is how many dots of the picture make a point of the page. May be called on any thread.
    init(_ page: InkPage, number: Int?, scale: Float, look: Look, _ engine: InkEngine) throws {
        self.page = page
        sheet = try DoseSheet(engine, box: page.whole, scale: scale)
        foot = number.flatMap { Foot(engine, look: look, date: page.info.created, number: $0) }
        guard let commands = engine.queue.makeCommandBuffer() else { throw InkEngine.Trouble(description: "The graphics chip does not answer.") }
        engine.draw(page.runs(), into: sheet, fresh: true, commands)
        commands.commit()
    }
}

/// The date on which a page was begun and its number, printed small at the foot: a picture with one channel.
final class Foot {
    let texture: MTLTexture
    let box: Box

    init?(_ engine: InkEngine, look: Look, date: Date, number: Int) {
        let scale: CGFloat = 4, height: Float = 24
        let width = Int(CGFloat(look.page.x) * scale), rows = Int(CGFloat(height) * scale)
        let low = SIMD2(0, look.page.y - height - 5)
        box = Box(low: low, high: low + SIMD2(look.page.x, height))
        guard let c = CGContext(data: nil, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        // Georgia has the old kind of figures, with tails.
        let font = CTFontCreateWithName("Georgia" as CFString, 11.5, nil)
        func text(_ string: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
                .init(kCTFontAttributeName as String): font,
                .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
                .init(kCTKernAttributeName as String): 0.3,
            ]))
        }
        let day = text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
        let count = text(number.formatted(.number.grouping(.never)))
        c.textPosition = CGPoint(x: CGFloat(look.marginAt > 0 ? look.marginAt + 12 : 40), y: 8)
        CTLineDraw(day, c)
        c.textPosition = CGPoint(x: CGFloat(look.page.x) - 40 - CTLineGetTypographicBounds(count, nil, nil, nil), y: 8)
        CTLineDraw(count, c)
        guard let data = c.data, let t = try? InkEngine.texture(engine.device, .r8Unorm, width, rows, "Foot", shared: true) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, width, rows), mipmapLevel: 0, withBytes: data, bytesPerRow: width)
        texture = t
    }
}
