import AppKit

/// Makes a PDF of every notebook in a folder of copied notes, beside them. The notes are read from a second copy, so that
/// the first stays exactly as it was on the iPad.
func printAll(_ folder: URL, _ progress: @escaping (String) -> Void) -> Int {
    let files = FileManager.default, place = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? files.removeItem(at: place) }
    guard let paper = Bundle.main.url(forResource: "paper", withExtension: "tile"), let engine = try? InkEngine(paper: paper),
          (try? files.createDirectory(at: place, withIntermediateDirectories: true)) != nil,
          (try? files.copyItem(at: folder.appendingPathComponent("Notebooks"), to: place.appendingPathComponent("Notebooks"))) != nil else { return 0 }
    let library = Library(root: place, pageSize: [1024, 1366])
    var made = 0
    for book in library.notebooks.sorted(by: { $0.created < $1.created }) {
        // Pages at the end on which nothing was written are left out, and notebooks without a line.
        let written = book.pages.lastIndex { !library.strokes(on: $0.id, in: book.id).isEmpty }
        guard let written else { continue }
        var url = folder.appendingPathComponent(Printer.name(book) + ".pdf"), n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = folder.appendingPathComponent("\(Printer.name(book)) \(n).pdf"); n += 1 }
        let pages = Array(book.pages[...written].enumerated()).map { ($0.element, $0.offset + 1) }
        if Printer.pdf(pages, of: book, library, engine, to: url, { progress("\(Printer.name(book)), page \($0 + 1) of \(pages.count)"); return true }) { made += 1 }
    }
    return made
}

/// "Ruled for iPad": a click puts the app on the iPad again for seven more days, and copies the notes to this Mac.
/// It runs Tools/ipad.sh, makes the PDFs, and says in plain words how far that is.
final class Renewal: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 212), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let head = NSTextField(labelWithString: ""), words = NSTextField(wrappingLabelWithString: ""), bar = NSProgressIndicator()
    private let button = NSButton(title: "Done", target: nil, action: nil), folder = NSButton(title: "Show my notes", target: nil, action: nil)
    private var job: Process?
    private var said = "", copied: String?, isNew = false
    private let project = Bundle.main.object(forInfoDictionaryKey: "RuledProject") as? String ?? ""

    /// What the script says, how far along that is, and what it means.
    private static let steps: [(says: String, share: Double, means: String)] = [
        ("Copying the notes", 0.10, "Copying your notes to this Mac, to be safe…"),
        ("Building", 0.25, "Preparing the app…"),
        ("Installing", 0.85, "Putting it on the iPad. Your notes stay where they are…"),
    ]

    func applicationDidFinishLaunching(_ n: Notification) {
        let picture = NSImageView(image: NSApp.applicationIconImage)
        picture.imageScaling = .scaleProportionallyUpOrDown
        head.font = NSFont(name: "Georgia", size: 21) ?? .systemFont(ofSize: 21)
        words.font = .systemFont(ofSize: 13)
        words.textColor = .secondaryLabelColor
        words.preferredMaxLayoutWidth = 336
        bar.isIndeterminate = false
        bar.maxValue = 1
        for (b, act) in [(button, #selector(pressed)), (folder, #selector(showNotes))] {
            b.target = self
            b.action = act
            b.bezelStyle = .rounded
            b.controlSize = .large
        }
        button.keyEquivalent = "\r"
        let row = NSStackView(views: [folder, button])
        let text = NSStackView(views: [head, words, bar, row])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 12
        let all = NSStackView(views: [picture, text])
        all.alignment = .top
        all.spacing = 22
        all.edgeInsets = NSEdgeInsets(top: 26, left: 26, bottom: 24, right: 26)
        all.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: content.topAnchor), all.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            all.trailingAnchor.constraint(equalTo: content.trailingAnchor), all.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
            picture.widthAnchor.constraint(equalToConstant: 104), picture.heightAnchor.constraint(equalToConstant: 104),
            bar.widthAnchor.constraint(equalToConstant: 336), content.widthAnchor.constraint(equalToConstant: 520), content.heightAnchor.constraint(equalToConstant: 212),
        ])
        window.contentView = content
        window.title = "Ruled for iPad"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    private func start() {
        (said, copied, isNew) = ("", nil, false)
        show("Putting Ruled on your iPad", "Looking for the iPad…", 0.03, nil)
        let script = project + "/Tools/ipad.sh"
        guard FileManager.default.fileExists(atPath: script) else {
            return show("The Ruled folder has moved", "It is no longer at \(project). Make this app again with Tools/make-mac-app.sh from where the folder is now.", nil, "Close")
        }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script, "renew"]
        p.standardOutput = out
        p.standardError = out
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.heard(String(decoding: data, as: UTF8.self)) }
        }
        p.terminationHandler = { [weak self] p in DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.ended(p.terminationStatus) } }
        job = p
        do { try p.run() } catch { show("That did not work", error.localizedDescription, nil, "Close") }
    }

    private func heard(_ text: String) {
        said += text
        for l in said.split(separator: "\n") {
            if l.hasPrefix("Copied "), let to = l.range(of: " pages to ") { (copied, isNew) = (String(l[to.upperBound...]), true) }
            if let same = l.range(of: "Nothing new since the copy in ") { (copied, isNew) = (String(l[same.upperBound...]), false) }
        }
        if let s = Self.steps.last(where: { said.contains($0.says) }) { show(head.stringValue, s.means, s.share, nil) }
    }

    private func ended(_ code: Int32) {
        let lines = said.split(separator: "\n").map(String.init)
        if code == 0, let l = lines.last(where: { $0.hasPrefix("Installed.") }) {
            let iso = l.components(separatedBy: "until ").last?.components(separatedBy: " ").first ?? ""
            let until = ISO8601DateFormatter().date(from: iso)?.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())
            let done = "It opens until \(until ?? iso). After that, or before, click this app again: seven more days."
            guard let copied, isNew else {
                job = nil
                return show("Ruled is on your iPad", done + (copied == nil ? "" : "\n\nThis Mac already has a copy of all your notes."), 1, "Done")
            }
            show(head.stringValue, "Making PDFs of your notes…", 0.92, nil)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let made = printAll(URL(fileURLWithPath: copied, isDirectory: true)) { page in DispatchQueue.main.async { self?.words.stringValue = "Making PDFs of your notes…\n\(page)" } }
                DispatchQueue.main.async {
                    self?.job = nil
                    self?.show("Ruled is on your iPad", done + "\n\nYour notes are also on this Mac now" + (made > 0 ? ", with \(made == 1 ? "a PDF" : "PDFs") to read." : "."), 1, "Done")
                }
            }
        } else {
            job = nil
            let missing = lines.filter { $0.hasPrefix("MISSING: ") }.map { String($0.dropFirst(9)) }
            let why = missing.isEmpty ? (lines.last ?? "It stopped without saying why.") : missing.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "\n")
            show(missing.isEmpty ? "That did not work" : "Something is missing", why.replacingOccurrences(of: "No iPad found.", with: "The iPad was not found."), nil, "Try again")
        }
    }

    private func show(_ title: String, _ text: String, _ share: Double?, _ press: String?) {
        head.stringValue = title
        words.stringValue = text
        bar.isHidden = share == nil || share == 1
        bar.doubleValue = share ?? 0
        button.isHidden = press == nil
        button.title = press ?? ""
        folder.isHidden = copied == nil || press == nil
    }

    @objc private func pressed() { button.title == "Try again" ? start() : NSApp.terminate(nil) }
    @objc private func showNotes() { if let copied { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: copied)]) } }

    func windowShouldClose(_ w: NSWindow) -> Bool {
        guard job != nil else { return true }
        words.stringValue = "One moment: it is still working."
        return false
    }
}

// `-pdf FOLDER` only makes the PDFs.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "-pdf" {
    print("\(printAll(URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)) { print($0) }) PDFs made")
    exit(0)
}
let app = NSApplication.shared
let renewal = Renewal()
app.delegate = renewal
app.setActivationPolicy(.regular)
app.run()
