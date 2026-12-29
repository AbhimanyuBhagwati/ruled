import Foundation
import simd

// Breaks everything about the notes on disk that can break, and looks whether a line gets lost. Run by Tools/check.sh.

var passed = 0, failed = 0
func check(_ what: String, _ good: Bool, line: UInt = #line) {
    if good { passed += 1 } else { failed += 1; print("  FAILED  \(what)  (line \(line))") }
}

/// Lets the main queue run, where the library reports trouble.
func settle(_ library: Library? = nil) {
    library?.finishWriting()
    RunLoop.main.run(until: .now.addingTimeInterval(0.05))
}

var troubles: [Library.Trouble] = []
let ear = NotificationCenter.default.addObserver(forName: Library.troubled, object: nil, queue: nil) { troubles.append($0.object as! Library.Trouble) }
func refused() -> Bool { defer { troubles = [] }; return troubles.contains { if case .unwritten = $0 { true } else { false } } }
func unreadable() -> Bool { defer { troubles = [] }; return troubles.contains { if case .unreadable = $0 { true } else { false } } }

let files = FileManager.default
let bench = files.temporaryDirectory.appendingPathComponent("ruled-checks-\(UUID().uuidString)", isDirectory: true)
try files.createDirectory(at: bench, withIntermediateDirectories: true)
defer { try? files.removeItem(at: bench) }
let size = SIMD2<Float>(1024, 1366)

func some(_ n: Int, _ tool: Tool = .graphite, _ grade: Grade = .medium, make: UInt16 = Lead.newest) -> Stroke {
    Stroke(tool: tool, grade: grade, make: make, nodes: (0 ..< n).map { i in
        Node(x: .random(in: 0 ... 1024), y: .random(in: 0 ... 1366), force: .random(in: 0 ... 1), altitude: .random(in: 0 ... 1.57), azimuth: .random(in: -3.1 ... 3.1), time: Float(i) / 240)
    })
}

func alike(_ a: [Stroke], _ b: [Stroke]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { p, q in
        p.id == q.id && p.tool == q.tool && p.grade == q.grade && p.seed == q.seed && p.make == q.make && p.nodes.count == q.nodes.count && zip(p.nodes, q.nodes).allSatisfy { m, n in
            m.x == n.x && m.y == n.y && m.time == n.time && abs(m.force - n.force) < 2e-5 && abs(m.altitude - n.altitude) < 5e-5 && abs(Node.turn(from: m.azimuth, to: n.azimuth)) < 2e-4
        }
    }
}

// MARK: A page as a file

let all = Tool.allCases.flatMap { t in Grade.allCases.flatMap { g in [some(40, t, g), some(1, t, g, make: 0)] } } + [some(0), some(5000)]
let packed = try PageFile.pack(all)
check("A page comes back as it was", try alike(PageFile.unpack(packed), all))
check("An empty page too", try PageFile.unpack(PageFile.pack([])).isEmpty)
var crashedNot = 0
for cut in stride(from: 0, to: packed.count, by: max(packed.count / 400, 1)) {
    do { _ = try PageFile.unpack(packed.prefix(cut)); check("Half a file passes for a whole one (\(cut) bytes)", false) } catch { crashedNot += 1 }
}
check("Every half file is seen as one", crashedNot > 300)
var dice = SystemRandomNumberGenerator()
for _ in 0 ..< 3000 {
    var bad = packed
    for _ in 0 ... Int.random(in: 0 ... 5) { bad[Int.random(in: 0 ..< bad.count, using: &dice)] = UInt8.random(in: 0 ... 255) }
    if let read = try? PageFile.unpack(bad) { for s in read.prefix(3) { _ = s.nodes.last } }
}
check("Three thousand spoiled files brought nothing down", true)

// The same nodes give the same marks, one by one under the hand or all at once from the file.
let line = some(300)
var track = Track(lead: Lead(line.tool, line.grade, line.make), seed: line.seed), byHand: [Dab] = []
for n in line.nodes { track.add(n, into: &byHand) }
track.finish(into: &byHand)
let atOnce = line.dabs()
check("A line looks the same when the page is opened again", byHand.count == atOnce.count && zip(byHand, atOnce).allSatisfy { $0.at == $1.at && $0.dose == $1.dose && $0.axis == $1.axis })

// MARK: The library

func library(_ name: String) -> Library { Library(root: bench.appendingPathComponent(name, isDirectory: true), pageSize: size) }
func pages(_ n: Int) -> [PageInfo] { (0 ..< n).map { PageInfo(id: UUID(), created: .now.addingTimeInterval(Double($0)), width: size.x, height: size.y, edition: 0) } }

do {
    let one = library("plain"), book = one.add(Notebook(cover: .red, paper: .green, ruling: .college, pages: pages(3)))
    let lines = [some(20), some(30, .eraser)]
    one.save(lines, on: book.pages[1].id, in: book.id)
    one.change(book.id) { $0.at = 1; $0.title = "Grüße / 你好 ✏️" }
    settle(one)
    let two = library("plain")
    check("A notebook is there again", two.notebooks.count == 1 && two.notebooks[0].title == "Grüße / 你好 ✏️" && two.notebooks[0].at == 1 && two.notebooks[0].paper == .green)
    check("And its lines", alike(two.strokes(on: book.pages[1].id, in: book.id), lines))
    check("A page without lines has no file", !files.fileExists(atPath: two.root.appendingPathComponent("Notebooks/\(book.id)/\(book.pages[0].id).ink").path))

    // Torn out and put back, in the same place.
    two.removePage(book.pages[1].id, from: book.id)
    settle(two)
    check("A torn out page is gone", two[book.id]!.pages.map(\.id) == [book.pages[0].id, book.pages[2].id])
    two.putBack(book.pages[1], at: 1, in: book.id)
    settle(two)
    check("And back where it was", two[book.id]!.pages.map(\.id) == book.pages.map(\.id) && alike(two.strokes(on: book.pages[1].id, in: book.id), lines))
    // Thrown away and put back.
    let whole = two[book.id]!
    two.remove(book.id)
    settle(two)
    check("A notebook in the bin is not on the shelf", library("plain").notebooks.isEmpty)
    two.putBack(whole)
    settle(two)
    check("Put back it has its lines", alike(library("plain").strokes(on: book.pages[1].id, in: book.id), lines))
    // Pages at the end that were only leafed through go, written ones stay.
    two.change(book.id) { $0.at = 0 }
    two.trim(book.id)
    check("Empty pages at the end go", two[book.id]!.pages.map(\.id) == [book.pages[0].id, book.pages[1].id])
    check("Nothing went wrong meanwhile", troubles.isEmpty)
}

do {
    let one = library("lost"), book = one.add(Notebook(cover: .blue, pages: pages(3)))
    for (i, p) in book.pages.enumerated() { one.save([some(10 + i)], on: p.id, in: book.id); one.finishWriting(); usleep(20_000) }
    settle(one)
    let place = one.root.appendingPathComponent("Notebooks/\(book.id)"), list = place.appendingPathComponent("notebook.json")
    try Data("{ \"at\" : ".utf8).write(to: list)
    let two = library("lost")
    check("Without its list a notebook is put together from its pages", two.notebooks.first?.pages.map(\.id) == book.pages.map(\.id))
    check("With the right size", two.notebooks.first?.pages.allSatisfy { $0.size == size } == true)
    check("The broken list is kept", (try files.contentsOfDirectory(atPath: place.path)).contains { $0.hasPrefix("notebook.damaged-") })
    try? files.removeItem(at: list)
    check("The same when the list is gone", library("lost").notebooks.first?.pages.count == 3)

    // One page is broken: it is put aside, and what is written then does not touch it.
    let bad = book.pages[1], file = place.appendingPathComponent("\(bad.id).ink"), half = try Data(contentsOf: file).prefix(60)
    try half.write(to: file)
    let three = library("lost")
    check("A broken page is empty", three.strokes(on: bad.id, in: book.id).isEmpty)
    settle()
    check("Somebody is told", unreadable())
    three.save([some(5)], on: bad.id, in: book.id)
    settle(three)
    let aside = try files.contentsOfDirectory(at: place, includingPropertiesForKeys: nil).filter { $0.pathExtension.hasPrefix("damaged") && $0.lastPathComponent.hasPrefix(bad.id.uuidString) }
    check("What was left of it is kept", aside.count == 1 && (try? Data(contentsOf: aside[0])) == Data(half))
    check("The other pages are whole", three.strokes(on: book.pages[0].id, in: book.id).first?.nodes.count == 10 && three.strokes(on: book.pages[2].id, in: book.id).first?.nodes.count == 12)
}

do {
    // The disk refuses everything for a while.
    let one = library("refused"), book = one.add(Notebook(cover: .black, pages: pages(3)))
    settle(one)
    let place = one.root.appendingPathComponent("Notebooks/\(book.id)")
    let first = [some(11)], second = [some(12)], third = [some(13)]
    try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.path)
    one.save(first, on: book.pages[0].id, in: book.id)
    one.save(second, on: book.pages[1].id, in: book.id)
    one.save(third, on: book.pages[2].id, in: book.id)
    settle(one)
    check("Somebody is told that lines are not saved", refused())
    check("The lines are still there after turning on", alike(one.strokes(on: book.pages[0].id, in: book.id), first) && alike(one.strokes(on: book.pages[1].id, in: book.id), second))
    // Meanwhile a page is torn out and put back.
    one.removePage(book.pages[2].id, from: book.id)
    one.putBack(book.pages[2], at: 2, in: book.id)
    settle(one)
    troubles = []
    one.tryAgain()
    settle(one)
    check("Trying in vain says so again", refused())
    try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: place.path)
    one.tryAgain()
    settle(one)
    check("Then it works", !refused())
    let two = library("refused")
    check("And nothing was lost", alike(two.strokes(on: book.pages[0].id, in: book.id), first) && alike(two.strokes(on: book.pages[1].id, in: book.id), second) && alike(two.strokes(on: book.pages[2].id, in: book.id), third))
}

do {
    let one = library("bin"), a = one.add(Notebook(cover: .black, pages: pages(1))), b = one.add(Notebook(cover: .red, pages: pages(1)))
    one.save([some(3)], on: a.pages[0].id, in: a.id)
    one.save([some(3)], on: b.pages[0].id, in: b.id)
    one.remove(a.id); one.remove(b.id)
    settle(one)
    let bin = one.root.appendingPathComponent("Removed")
    try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-31 * 86400)], ofItemAtPath: bin.appendingPathComponent(a.id.uuidString).path)
    try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-29 * 86400)], ofItemAtPath: bin.appendingPathComponent(b.id.uuidString).path)
    settle(library("bin"))
    check("The bin keeps things for 30 days and no longer", try files.contentsOfDirectory(atPath: bin.path) == [b.id.uuidString])
}

// Many threads read while the hand writes.
do {
    let one = library("busy"), book = one.add(Notebook(cover: .green, pages: pages(8)))
    let last = book.pages.map { _ in [some(50), some(60)] }
    DispatchQueue.concurrentPerform(iterations: 64) { i in
        let p = i % 8
        if i % 3 == 0 { _ = one.strokes(on: book.pages[p].id, in: book.id) } else { one.save(i >= 56 || i % 2 == 0 ? last[p] : [some(20)], on: book.pages[p].id, in: book.id) }
    }
    for (p, l) in zip(book.pages, last) { one.save(l, on: p.id, in: book.id) }
    settle(one)
    let two = library("busy")
    check("The last word counts", zip(book.pages, last).allSatisfy { alike(two.strokes(on: $0.id, in: book.id), $1) })
}

print("\(passed) checks passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
