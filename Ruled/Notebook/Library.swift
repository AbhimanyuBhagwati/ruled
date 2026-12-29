import Foundation
import simd

/// The board a notebook is bound in.
enum Cover: String, CaseIterable, Codable {
    case black, blue, red, green
}

struct PageInfo: Codable, Identifiable, Equatable {
    let id: UUID
    var created: Date
    /// Points; 132 to the inch.
    var width: Float
    var height: Float
    /// Changes with every change on the page, so that small pictures of it know when they are out of date.
    var edition: Int

    var size: SIMD2<Float> { SIMD2(width, height) }
}

struct Notebook: Codable, Identifiable, Equatable {
    let id: UUID
    var created: Date
    var cover: Cover
    var paper: PaperKind
    var ruling: Ruling
    var pages: [PageInfo]
    /// The page it was left open at.
    var at: Int
    /// What is on the label, if it was typed; most people will write it by hand.
    var title: String?
    var labelEdition: Int
    /// When it was last opened.
    var used: Date?

    init(id: UUID = UUID(), created: Date = .now, cover: Cover, paper: PaperKind = .cream, ruling: Ruling = .wide, pages: [PageInfo] = []) {
        self.id = id
        self.created = created
        self.cover = cover
        self.paper = paper
        self.ruling = ruling
        self.pages = pages
        at = 0
        labelEdition = 0
    }
}

/// All notebooks, and the only one who reads and writes their files.
///
///     Documents/Notebooks/<notebook>/notebook.json    what it is bound in, its paper, its pages in their order
///     Documents/Notebooks/<notebook>/<page>.ink       the lines on one page (PageFile)
///     Documents/Notebooks/<notebook>/label.ink        what is written on the label
///     Documents/Removed/                              what was thrown away in the last 30 days
///
/// A page is written soon after every line, and at once when the app is left. A file is always replaced as a whole. What
/// could not be written is kept and tried again; what cannot be read is put aside and never written over.
final class Library {
    static let changed = Notification.Name("LibraryChanged")

    let root: URL
    /// The size of a new page, and of one whose size was lost.
    let pageSize: SIMD2<Float>
    private(set) var notebooks: [Notebook] = []
    private let disk = DispatchQueue(label: "Disk", qos: .userInitiated)

    private var shelf: URL { root.appendingPathComponent("Notebooks", isDirectory: true) }
    private var bin: URL { root.appendingPathComponent("Removed", isDirectory: true) }

    init(root: URL, pageSize: SIMD2<Float>) {
        self.root = root
        self.pageSize = pageSize
        try? FileManager.default.createDirectory(at: shelf, withIntermediateDirectories: true)
        for folder in (try? FileManager.default.contentsOfDirectory(at: shelf, includingPropertiesForKeys: nil)) ?? [] {
            if let book = read(folder) { notebooks.append(book) }
        }
        notebooks.sort { ($0.used ?? $0.created) > ($1.used ?? $1.created) }
        emptyBin()
    }

    /// Reads a notebook's list of pages. If that list is lost or broken, the pages themselves are still there, and the
    /// notebook is put together again from them.
    private func read(_ folder: URL) -> Notebook? {
        guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
        let file = folder.appendingPathComponent("notebook.json")
        let loose = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.pathExtension == "ink" }
            .compactMap { url -> PageInfo? in
                guard let page = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
                let made = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return PageInfo(id: page, created: made, width: pageSize.x, height: pageSize.y, edition: 0)
            }
        if let data = try? Data(contentsOf: file) {
            if var book = try? JSONDecoder.plain.decode(Notebook.self, from: data), book.id == id {
                let known = Set(book.pages.map(\.id))
                book.pages += loose.filter { !known.contains($0.id) }.sorted { $0.created < $1.created }
                return book
            }
            try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("notebook.damaged-\(Int(Date.now.timeIntervalSince1970)).json"))
        }
        guard !loose.isEmpty else { return nil }
        let pages = loose.sorted { $0.created < $1.created }
        return Notebook(id: id, created: pages[0].created, cover: .black, pages: pages)
    }

    subscript(id: UUID) -> Notebook? { notebooks.first { $0.id == id } }

    // MARK: Notebooks

    @discardableResult
    func add(_ book: Notebook) -> Notebook {
        notebooks.insert(book, at: 0)
        save(book)
        NotificationCenter.default.post(name: Self.changed, object: self)
        return book
    }

    func change(_ id: UUID, _ edit: (inout Notebook) -> Void) {
        guard let i = notebooks.firstIndex(where: { $0.id == id }) else { return }
        let before = notebooks[i]
        edit(&notebooks[i])
        guard notebooks[i] != before else { return }
        save(notebooks[i])
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    /// The one used last comes first.
    func sort() { notebooks.sort { ($0.used ?? $0.created) > ($1.used ?? $1.created) } }

    func remove(_ id: UUID) {
        guard let i = notebooks.firstIndex(where: { $0.id == id }) else { return }
        notebooks.remove(at: i)
        let from = folder(id), to = bin.appendingPathComponent(id.uuidString)
        disk.async { [self] in discard(from, to: to) }
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    func putBack(_ book: Notebook) {
        let from = bin.appendingPathComponent(book.id.uuidString), to = folder(book.id)
        disk.async { [self] in move(from, to: to) }
        notebooks.append(book)
        sort()
        save(book)
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    private func save(_ book: Notebook) {
        let folder = folder(book.id)
        disk.async {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try JSONEncoder.plain.encode(book).write(to: folder.appendingPathComponent("notebook.json"), options: .atomic)
            } catch { Self.report(.unwritten(error.localizedDescription)) }
        }
    }

    private func folder(_ book: UUID) -> URL { shelf.appendingPathComponent(book.uuidString, isDirectory: true) }

    // MARK: Pages

    private func file(_ page: UUID, in book: UUID) -> URL { folder(book).appendingPathComponent(page.uuidString + ".ink") }

    /// The lines on a page. A file that cannot be read is put aside, never written over.
    func strokes(on page: UUID, in book: UUID) -> [Stroke] {
        read(file(page, in: book))
    }

    func save(_ strokes: [Stroke], on page: UUID, in book: UUID) {
        write(strokes, to: file(page, in: book))
    }

    func label(of book: UUID) -> [Stroke] { read(folder(book).appendingPathComponent("label.ink")) }

    func saveLabel(_ strokes: [Stroke], of book: UUID) { write(strokes, to: folder(book).appendingPathComponent("label.ink")) }

    func removePage(_ page: UUID, from book: UUID) {
        change(book) { b in
            guard let i = b.pages.firstIndex(where: { $0.id == page }) else { return }
            b.pages.remove(at: i)
            if b.at > i { b.at -= 1 }
            b.at = min(b.at, max(b.pages.count - 1, 0))
        }
        let from = file(page, in: book), to = bin.appendingPathComponent(from.lastPathComponent)
        disk.async { [self] in discard(from, to: to) }
    }

    func putBack(_ page: PageInfo, at i: Int, in book: UUID) {
        let to = file(page.id, in: book), from = bin.appendingPathComponent(to.lastPathComponent)
        disk.async { [self] in move(from, to: to) }
        change(book) { b in
            guard !b.pages.contains(where: { $0.id == page.id }) else { return }
            b.pages.insert(page, at: min(max(i, 0), b.pages.count))
        }
    }

    /// Takes away the empty pages at the end that were only leafed through.
    func trim(_ id: UUID) {
        guard let book = self[id] else { return }
        let written = Set(disk.sync { (try? FileManager.default.contentsOfDirectory(atPath: folder(id).path)) ?? [] })
        var keep = book.pages.count
        while keep > max(book.at + 1, 1), !written.contains(book.pages[keep - 1].id.uuidString + ".ink") { keep -= 1 }
        if keep < book.pages.count { change(id) { $0.pages.removeSubrange(keep...) } }
    }

    private func read(_ url: URL) -> [Stroke] {
        disk.sync {
            if let kept = unwritten[url.path] { return kept }
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            do { return try PageFile.unpack(Data(contentsOf: url)) } catch {
                let aside = url.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date.now.timeIntervalSince1970))")
                try? FileManager.default.moveItem(at: url, to: aside)
                Self.report(.unreadable(aside.lastPathComponent))
                return []
            }
        }
    }

    /// Lines that are not on the disk yet because it refused them, by the path they belong to. Used on `disk` only.
    private var unwritten: [String: [Stroke]] = [:]

    /// A page without a line on it has no file.
    private func write(_ strokes: [Stroke], to url: URL) {
        disk.async { [self] in
            unwritten[url.path] = strokes
            writeAll()
        }
    }

    private func writeAll() {
        var last: Error?
        for (path, strokes) in unwritten {
            let url = URL(fileURLWithPath: path)
            do {
                if strokes.isEmpty {
                    if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                } else {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try PageFile.pack(strokes).write(to: url, options: .atomic)
                }
                unwritten[path] = nil
            } catch { last = error }
        }
        if let last { Self.report(.unwritten(last.localizedDescription)) }
    }

    /// Writes again what the disk has refused.
    func tryAgain() { disk.async { [self] in writeAll() } }

    /// Waits until everything is on disk.
    func finishWriting() { disk.sync {} }

    // MARK: The bin

    private func discard(_ from: URL, to: URL) {
        let files = FileManager.default
        try? files.createDirectory(at: bin, withIntermediateDirectories: true)
        if files.fileExists(atPath: from.path) { try? files.removeItem(at: to) }
        move(from, to: to)
        try? files.setAttributes([.modificationDate: Date.now], ofItemAtPath: to.path)
    }

    /// Moves a page or a whole notebook, with the lines of it that are not on the disk yet.
    private func move(_ from: URL, to: URL) {
        try? FileManager.default.moveItem(at: from, to: to)
        for (path, strokes) in unwritten where path == from.path || path.hasPrefix(from.path + "/") {
            unwritten[path] = nil
            unwritten[to.path + path.dropFirst(from.path.count)] = strokes
        }
    }

    private func emptyBin() {
        disk.async { [bin] in
            let files = FileManager.default
            for url in (try? files.contentsOfDirectory(at: bin, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                let thrown = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
                if thrown < .now.addingTimeInterval(-30 * 86400) { try? files.removeItem(at: url) }
            }
        }
    }

    enum Trouble {
        /// Lines are not on the disk yet, for this reason.
        case unwritten(String)
        /// A page could not be read. Its file now has this name.
        case unreadable(String)
    }

    /// Posted when something went wrong with a file, with a `Trouble`: it must not go unnoticed.
    static let troubled = Notification.Name("LibraryTroubled")

    private static func report(_ trouble: Trouble) {
        DispatchQueue.main.async { NotificationCenter.default.post(name: troubled, object: trouble) }
    }
}

extension JSONEncoder {
    static let plain: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
}

extension JSONDecoder {
    static let plain: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
