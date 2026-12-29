import CoreGraphics
import Foundation

/// The things in the margin, drawn as they are: wooden pencils with a sharpened end, and a pink eraser. They point to
/// the right; (0, 0) is the upper left corner.
enum PencilArt {
    private struct Paint { let light, main, dark: UInt32 }

    /// On dark paper the first pencil has a white lead.
    static func draw(_ tool: Tool, _ c: CGContext, _ size: CGSize, night: Bool = false) {
        switch tool {
        case .graphite: pencil(c, size, half: 10.5, Paint(light: 0xFAD067, main: 0xF1B22F, dark: 0xCF8C1C), lead: night ? 0xF1EDE4 : 0x3B3A3F, core: 0.26)
        case .blue: pencil(c, size, half: 10.5, Paint(light: 0x5F8CD0, main: 0x2D5CAC, dark: 0x1C3F80), lead: 0x2450A0, core: 0.32)
        case .red: pencil(c, size, half: 10.5, Paint(light: 0xE4695E, main: 0xC5342C, dark: 0x92211C), lead: 0xC02C25, core: 0.32)
        case .yellow: pencil(c, size, half: 13.5, Paint(light: 0xF3E0BA, main: 0xE6C997, dark: 0xC39B63), lead: 0xFFCD1F, core: 0.44, ring: 0xF5C21A)
        case .eraser: eraser(c, size)
        }
    }

    private static func ink(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func shade(_ c: CGContext, _ colours: [(CGFloat, CGColor)], from: CGPoint, to: CGPoint) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours.map(\.1) as CFArray, locations: colours.map(\.0)) else { return }
        c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func pencil(_ c: CGContext, _ size: CGSize, half: CGFloat, _ paint: Paint, lead: UInt32, core: CGFloat, ring: UInt32? = nil) {
        let mid = size.height / 2, tip = size.width - 6, cone = half * 3.1, end = tip - cone
        let top = mid - half, bottom = mid + half
        // The sharpened end, its point a little worn.
        let wood = CGMutablePath()
        wood.move(to: CGPoint(x: end - 3, y: top))
        wood.addLine(to: CGPoint(x: end, y: top))
        wood.addLine(to: CGPoint(x: tip - 2.4, y: mid - 1.3))
        wood.addQuadCurve(to: CGPoint(x: tip - 2.4, y: mid + 1.3), control: CGPoint(x: tip + 0.8, y: mid))
        wood.addLine(to: CGPoint(x: end, y: bottom))
        wood.addLine(to: CGPoint(x: end - 3, y: bottom))
        wood.closeSubpath()
        let all = CGMutablePath()
        all.addPath(wood)
        all.addRect(CGRect(x: -20, y: top, width: end + 20, height: half * 2))

        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -2.2), blur: 5, color: ink(0x2A2418, 0.42))
        c.setFillColor(ink(paint.main))
        c.addPath(all)
        c.fillPath(using: .winding)
        c.restoreGState()

        c.saveGState()
        c.addPath(wood)
        c.clip()
        shade(c, [(0, ink(0xF4DDB2)), (0.42, ink(0xE8C690)), (0.8, ink(0xCFA36A)), (1, ink(0xB2844C))], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: bottom))
        c.setLineWidth(0.5)
        for i in 1 ..< 6 {
            c.setStrokeColor(ink(0x8F6433, 0.20))
            c.move(to: CGPoint(x: end - 4, y: top + half * 2 * CGFloat(i) / 6))
            c.addLine(to: CGPoint(x: tip, y: mid))
            c.strokePath()
        }
        // The lead, with an uneven line where the wood begins.
        let from = tip - cone * core
        let point = CGMutablePath()
        point.move(to: CGPoint(x: from, y: top))
        point.addQuadCurve(to: CGPoint(x: from, y: bottom), control: CGPoint(x: from - 3.5, y: mid))
        point.addLine(to: CGPoint(x: tip + 4, y: bottom))
        point.addLine(to: CGPoint(x: tip + 4, y: top))
        point.closeSubpath()
        c.addPath(point)
        c.clip()
        c.setFillColor(ink(lead))
        c.fill(CGRect(x: from - 6, y: top, width: cone, height: half * 2))
        shade(c, [(0, ink(0xFFFFFF, 0.38)), (0.42, ink(0xFFFFFF, 0.05)), (0.62, ink(0x000000, 0.0)), (1, ink(0x000000, 0.34))],
              from: CGPoint(x: 0, y: mid - half * core), to: CGPoint(x: 0, y: mid + half * core))
        c.restoreGState()

        // Three of the six sides. The paint ends in a curve on each, where the sharpener met it.
        let edges: [CGFloat] = [top, top + half * 0.56, bottom - half * 0.56, bottom]
        for (i, colour) in [paint.light, paint.main, paint.dark].enumerated() {
            let a = edges[i], b = edges[i + 1]
            let side = CGMutablePath()
            side.move(to: CGPoint(x: -20, y: a))
            side.addLine(to: CGPoint(x: end - 1, y: a))
            side.addQuadCurve(to: CGPoint(x: end - 1, y: b), control: CGPoint(x: end + (i == 1 ? 9 : 5), y: (a + b) / 2))
            side.addLine(to: CGPoint(x: -20, y: b))
            side.closeSubpath()
            c.setFillColor(ink(colour))
            c.addPath(side)
            c.fillPath()
        }
        if let ring {
            for (i, alpha) in [0.0, 0.10, 0.28].enumerated() {
                let r = CGRect(x: end - 17, y: edges[i], width: 7, height: edges[i + 1] - edges[i])
                c.setFillColor(ink(ring)); c.fill(r)
                c.setFillColor(ink(0x6A4500, alpha)); c.fill(r)
            }
        }
        // Lacquer shines.
        c.setFillColor(ink(0xFFFFFF, 0.34))
        c.addPath(CGPath(roundedRect: CGRect(x: -20, y: top + half * 0.62, width: end + 14, height: 1.5), cornerWidth: 0.75, cornerHeight: 0.75, transform: nil))
        c.fillPath()
        c.setFillColor(ink(0x000000, 0.10))
        c.fill(CGRect(x: -20, y: bottom - 1.2, width: end + 18, height: 1.2))
    }

    private static func eraser(_ c: CGContext, _ size: CGSize) {
        let h: CGFloat = 28, top = (size.height - h) / 2, right = size.width - 12
        func block(_ y0: CGFloat, _ y1: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -20, y: y0))
            p.addLine(to: CGPoint(x: right - 13, y: y0))
            p.addQuadCurve(to: CGPoint(x: right - 5, y: y0 + 6), control: CGPoint(x: right - 7, y: y0))
            p.addLine(to: CGPoint(x: right + 1, y: y1 - 6))
            p.addQuadCurve(to: CGPoint(x: right - 5, y: y1), control: CGPoint(x: right + 2, y: y1))
            p.addLine(to: CGPoint(x: -20, y: y1))
            p.closeSubpath()
            return p
        }
        let body = block(top, top + h)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -2.2), blur: 5, color: ink(0x2A2418, 0.42))
        c.setFillColor(ink(0xDB7C76))
        c.addPath(body)
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(body)
        c.clip()
        shade(c, [(0, ink(0xF0A8A1)), (0.30, ink(0xE58E88)), (0.72, ink(0xD97771)), (1, ink(0xB95A55))], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: top + h))
        // The end that has been used is rubbed round and dirty with lead.
        shade(c, [(0, ink(0x4A4347, 0)), (1, ink(0x4A4347, 0.42))], from: CGPoint(x: right - 13, y: top), to: CGPoint(x: right + 3, y: top + 4))
        c.setFillColor(ink(0xFFFFFF, 0.26))
        c.fill(CGRect(x: -20, y: top + 2, width: right + 4, height: 1.4))
        c.restoreGState()
    }
}
