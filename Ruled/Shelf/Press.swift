import UIKit

/// Makes a PDF of pages and offers it to other apps.
enum Press {
    static func share(_ pages: [(PageInfo, Int)], of book: Notebook, _ library: Library, _ engine: InkEngine, from: UIViewController, at source: UIView) {
        guard !pages.isEmpty else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(Printer.name(book) + (pages.count == 1 ? ", page \(pages[0].1)" : "") + ".pdf")
        var stopped = false
        let notice = pages.count > 3 ? Notice.show("Printing page 1 of \(pages.count)", in: from.view, button: "Stop", stays: true) { stopped = true } : nil
        DispatchQueue.global(qos: .userInitiated).async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let good = Printer.pdf(pages, of: book, library, engine, to: url) { done in
                DispatchQueue.main.async { notice?.text = "Printing page \(done + 1) of \(pages.count)" }
                return !stopped
            }
            DispatchQueue.main.async {
                func clear() { try? FileManager.default.removeItem(at: folder) }
                notice?.close()
                guard good, !stopped, from.view.window != nil else {
                    if !good, !stopped { Notice.show("The PDF could not be made.", in: from.view) }
                    return clear()
                }
                let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                sheet.popoverPresentationController?.sourceView = source
                sheet.popoverPresentationController?.sourceRect = source.bounds
                sheet.completionWithItemsHandler = { _, _, _, _ in clear() }
                from.present(sheet, animated: true)
            }
        }
    }
}
