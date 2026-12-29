import UIKit
import simd

/// The outside of a notebook: marbled board, a cloth spine and a paper label.
enum CoverArt {
    /// The label as a small page of its own, in points of the page.
    static let labelSize = SIMD2<Float>(430, 196)

    static func labelLook() -> Look {
        var look = Look(.cream, .wide, page: labelSize)
        look.paper = colour(0xFBF6E8)
        (look.ruleTop, look.ruleGap, look.ruleBottom, look.marginAt, look.corner, look.gutter) = (82, 45, 172, 0, 0, 0)
        look.mottle = 0
        return look
    }

    /// Where the label is on a cover of this width.
    static func label(on width: CGFloat) -> CGRect {
        let w = width * 0.62
        return CGRect(x: width * 0.245, y: width * 0.21, width: w, height: w * CGFloat(labelSize.y / labelSize.x))
    }

    static func size(width: CGFloat) -> CGSize { CGSize(width: width, height: (width * 1.32).rounded()) }

    private static let marble = UIImage(named: "marble.png")?.cgImage

    static func paint(_ cover: Cover) -> (board: UIColor, light: UIColor) {
        switch cover {
        case .black: (UIColor(hex: 0x1D1C1A), UIColor(hex: 0xEFEBE0))
        case .blue: (UIColor(hex: 0x1D3F6B), UIColor(hex: 0xE4EAF0))
        case .red: (UIColor(hex: 0x86251F), UIColor(hex: 0xF3E4DC))
        case .green: (UIColor(hex: 0x1F523E), UIColor(hex: 0xE3ECE0))
        }
    }

    static func image(_ cover: Cover, label: CGImage?, title: String?, width: CGFloat, scale: CGFloat) -> UIImage {
        let size = size(width: width), all = CGRect(origin: .zero, size: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let c = context.cgContext, (board, light) = paint(cover)
            let shape = UIBezierPath(roundedRect: all, byRoundingCorners: [.topRight, .bottomRight], cornerRadii: CGSize(width: width * 0.055, height: width * 0.055))
            shape.addClip()
            board.setFill()
            c.fill(all)
            if let marble {
                c.saveGState()
                let side = width * 1.25
                c.clip(to: CGRect(x: 0, y: 0, width: side, height: side * CGFloat(marble.height) / CGFloat(marble.width)), mask: marble)
                light.withAlphaComponent(0.93).setFill()
                c.fill(all)
                c.restoreGState()
            }
            // The spine is covered with black cloth.
            let spine = CGRect(x: 0, y: 0, width: width * 0.135, height: size.height)
            UIColor(hex: 0x191816).setFill()
            c.fill(spine)
            c.setLineWidth(0.5)
            for y in stride(from: CGFloat(0), to: size.height, by: 1.5) {
                UIColor(white: 1, alpha: 0.035).setStroke()
                c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: spine.maxX, y: y)); c.strokePath()
            }
            gradient(c, [UIColor(white: 0, alpha: 0.45), UIColor(white: 1, alpha: 0.12), UIColor(white: 1, alpha: 0), UIColor(white: 0, alpha: 0.30)], [0, 0.32, 0.7, 1], from: 0, to: spine.maxX, in: spine)
            gradient(c, [UIColor(white: 0, alpha: 0.34), UIColor(white: 0, alpha: 0)], [0, 1], from: spine.maxX, to: spine.maxX + width * 0.03, in: CGRect(x: spine.maxX, y: 0, width: width * 0.03, height: size.height))

            // The label, with a printed frame.
            let plate = self.label(on: width), frame = plate.insetBy(dx: -width * 0.026, dy: -width * 0.026)
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: 0.6), blur: 1.6, color: UIColor(white: 0, alpha: 0.45).cgColor)
            UIColor(hex: 0xFBF6E8).setFill()
            UIBezierPath(roundedRect: frame, cornerRadius: width * 0.016).fill()
            c.restoreGState()
            if let label { UIImage(cgImage: label).draw(in: plate) }
            UIColor(hex: 0x3B3A38, alpha: 0.85).setStroke()
            let line = UIBezierPath(roundedRect: frame.insetBy(dx: width * 0.011, dy: width * 0.011), cornerRadius: width * 0.011)
            line.lineWidth = max(width * 0.0045, 0.5)
            line.stroke()
            if let title, !title.isEmpty {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                style.lineBreakMode = .byTruncatingTail
                let words = NSAttributedString(string: title, attributes: [.font: UIFont(name: "Georgia", size: width * 0.072) ?? .systemFont(ofSize: width * 0.072),
                                                                           .foregroundColor: UIColor(hex: 0x2E2D30), .paragraphStyle: style])
                words.draw(with: CGRect(x: plate.minX, y: plate.minY + plate.height * 0.40 - width * 0.078, width: plate.width, height: width * 0.1), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
            // The board is thick; its edge takes the light.
            gradient(c, [UIColor(white: 1, alpha: 0.10), UIColor(white: 1, alpha: 0), UIColor(white: 0, alpha: 0.16)], [0, 0.4, 1], from: 0, to: width, in: all)
            UIColor(white: 0, alpha: 0.35).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
    }

    private static func gradient(_ c: CGContext, _ colours: [UIColor], _ at: [CGFloat], from: CGFloat, to: CGFloat, in rect: CGRect) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours.map(\.cgColor) as CFArray, locations: at) else { return }
        c.saveGState()
        c.clip(to: rect)
        c.drawLinearGradient(g, start: CGPoint(x: from, y: 0), end: CGPoint(x: to, y: 0), options: [])
        c.restoreGState()
    }
}
