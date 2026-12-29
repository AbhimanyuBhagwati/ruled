import UIKit

/// Makes small pictures of pages and covers, out of sight, and keeps the last ones.
final class Prints {
    private let library: Library, engine: InkEngine
    private let kept = NSCache<NSString, UIImage>()
    private let work: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .userInitiated
        return q
    }()

    init(_ library: Library, _ engine: InkEngine) {
        (self.library, self.engine) = (library, engine)
        kept.totalCostLimit = 120 << 20
    }

    /// Hands over the picture at once if it is there, else as soon as it is made. The task can be cancelled.
    @discardableResult
    func page(_ page: PageInfo, _ number: Int, of book: Notebook, width: CGFloat, scale: CGFloat, _ done: @escaping (UIImage) -> Void) -> Operation? {
        let key = "\(page.id) \(page.edition) \(number) \(book.paper) \(book.ruling) \(width)"
        return make(key, done) { [library, engine] in
            let look = Look(book.paper, book.ruling, page: page.size), dots = Float(width * scale) / page.width
            let ink = InkPage(info: page, strokes: library.strokes(on: page.id, in: book.id), device: engine.device)
            // Drawn at twice the size and made smaller, so that thin lines stay smooth.
            guard let leaf = try? Leaf(ink, number: nil, scale: dots * 2, look: look, engine),
                  let large = engine.picture(leaf, look: look, scale: dots * 2) else { return nil }
            return Self.smaller(large, 2, scale)
        }
    }

    @discardableResult
    func cover(_ book: Notebook, width: CGFloat, scale: CGFloat, _ done: @escaping (UIImage) -> Void) -> Operation? {
        let key = "cover \(book.id) \(book.cover) \(book.labelEdition) \(book.title ?? "") \(width)"
        return make(key, done) { [library, engine] in
            let label = Self.label(library.label(of: book.id), engine, dots: Float(CoverArt.label(on: width).width * scale) / CoverArt.labelSize.x)
            return CoverArt.image(book.cover, label: label, title: book.title, width: width, scale: scale)
        }
    }

    static func label(_ strokes: [Stroke], _ engine: InkEngine, dots: Float) -> CGImage? {
        let look = CoverArt.labelLook()
        let info = PageInfo(id: UUID(), created: .now, width: look.page.x, height: look.page.y, edition: 0)
        guard let leaf = try? Leaf(InkPage(info: info, strokes: strokes, device: engine.device), number: nil, scale: dots * 2, look: look, engine),
              let large = engine.picture(leaf, look: look, scale: dots * 2) else { return nil }
        return smaller(large, 2, 1)?.cgImage
    }

    private func make(_ key: String, _ done: @escaping (UIImage) -> Void, _ draw: @escaping () -> UIImage?) -> Operation? {
        if let ready = kept.object(forKey: key as NSString) { done(ready); return nil }
        let job = BlockOperation()
        job.addExecutionBlock { [weak job, kept] in
            guard job?.isCancelled == false, let image = draw() else { return }
            kept.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
            DispatchQueue.main.async { if job?.isCancelled != true { done(image) } }
        }
        work.addOperation(job)
        return job
    }

    private static func smaller(_ image: CGImage, _ by: Int, _ scale: CGFloat) -> UIImage? {
        guard let c = CGContext(data: nil, width: image.width / by, height: image.height / by, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        return c.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
    }
}
