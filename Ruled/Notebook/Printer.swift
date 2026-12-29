import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pages as a PDF, in their real size.
enum Printer {
    /// Two dots to the point of the page, as on the screen: 264 to the inch. More of them, or a finer JPEG, cannot be told
    /// apart even four times enlarged, but make a page three times as heavy (810 instead of 270 KB).
    private static let scale: Float = 2
    private static let quality = 0.55

    /// The notebook's name if one was typed, else what it looks like.
    static func name(_ book: Notebook) -> String {
        let title = (book.title ?? "").components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>").union(.newlines)).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return title.isEmpty ? "\(book.cover.rawValue.capitalized) notebook" : String(title.prefix(80))
    }

    /// `progress` hears how many pages are done and says whether to go on.
    static func pdf(_ pages: [(PageInfo, Int)], of book: Notebook, _ library: Library, _ engine: InkEngine, to url: URL, _ progress: (Int) -> Bool = { _ in true }) -> Bool {
        guard let c = CGContext(url as CFURL, mediaBox: nil, [kCGPDFContextTitle: name(book)] as CFDictionary) else { return false }
        for (n, (page, number)) in pages.enumerated() {
            guard progress(n) else { c.closePDF(); return false }
            let good: Bool = autoreleasepool {
                let look = Look(book.paper, book.ruling, page: page.size)
                let ink = InkPage(info: page, strokes: library.strokes(on: page.id, in: book.id), device: engine.device)
                guard let leaf = try? Leaf(ink, number: number, scale: scale, look: look, engine),
                      let picture = engine.picture(leaf, look: look, scale: scale), let small = jpeg(picture) else { return false }
                // 132 points of the page and 72 of a PDF are an inch.
                var box = CGRect(x: 0, y: 0, width: CGFloat(page.width) * 72 / 132, height: CGFloat(page.height) * 72 / 132)
                c.beginPage(mediaBox: &box)
                c.draw(small, in: box)
                c.endPage()
                return true
            }
            guard good else { c.closePDF(); return false }
        }
        c.closePDF()
        return true
    }

    private static func jpeg(_ image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(to), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
