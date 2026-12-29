import Foundation
import simd

// Makes the notebooks that the tests of old notes need: a thick one, one with a very full page, one with damaged files
// and one that has lost its list of pages. Everything in them is scribbled by chance; nobody's handwriting is used.
//   demo FOLDER        writes FOLDER/Notebooks

var chance = SystemRandomNumberGenerator()
func any(_ r: ClosedRange<Float>) -> Float { .random(in: r, using: &chance) }

let page = SIMD2<Float>(1024, 1366), left: Float = 150, first: Float = 164, row: Float = 45.5

/// One letter: a few loops, 240 reports a second.
func letter(at corner: SIMD2<Float>, _ tool: Tool = .graphite) -> Stroke {
    let n = 85, turns = any(1.2 ... 2.6), wide = any(4 ... 7), high = any(7 ... 11), press = any(0.17 ... 0.30), turned = any(0 ... 6)
    let nodes = (0 ..< n).map { i -> Node in
        let s = Float(i) / Float(n - 1), a = turned + s * turns * 2 * .pi
        return Node(x: corner.x + s * 9 + wide * cos(a), y: corner.y - 9 + high * sin(a) * (0.7 + 0.3 * cos(a * 0.5)),
                    force: press * min(s * 9, 1) * min((1 - s) * 7 + 0.2, 1), altitude: 0.89, azimuth: 1.1, time: Float(i) / 240)
    }
    return Stroke(tool: tool, grade: .medium, seed: .random(in: 1 ... .max), nodes: nodes)
}

func line(_ letters: Int, row r: Int, _ tool: Tool = .graphite) -> [Stroke] {
    (0 ..< letters).map { letter(at: SIMD2(left + Float($0) * 22, first + row * Float(r) - 4), tool) }
}

/// Shading with the side of the lead.
func shade(_ corner: SIMD2<Float>, _ size: SIMD2<Float>) -> Stroke {
    var nodes: [Node] = [], x: Float = 0, down = true
    while x < size.x {
        for k in 0 ... 12 {
            let s = Float(k) / 12
            nodes.append(Node(x: corner.x + x + s * 2.5, y: corner.y + size.y * (down ? s : 1 - s), force: 0.1 + 0.3 * x / size.x, altitude: 0.40, azimuth: 0.3, time: Float(nodes.count) / 240))
        }
        x += 5
        down.toggle()
    }
    return Stroke(tool: .graphite, grade: .medium, seed: .random(in: 1 ... .max), nodes: nodes)
}

func notes(_ i: Int) -> [Stroke] {
    line(6 + i % 9, row: 0, .red) + (0 ..< 2 + i % 7).flatMap { line(12 + (i * 7 + $0 * 5) % 24, row: 2 + $0) }
}

let files = FileManager.default, root = URL(fileURLWithPath: CommandLine.arguments[1]), shelf = root.appendingPathComponent("Notebooks")
precondition(!files.fileExists(atPath: root.path), "The folder must be new")

func make(_ cover: Cover, _ title: String?, at: Int = 0, _ pages: [[Stroke]]) throws -> URL {
    var book = Notebook(cover: cover)
    let folder = shelf.appendingPathComponent(book.id.uuidString)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    for (i, strokes) in pages.enumerated() {
        let info = PageInfo(id: UUID(), created: Date(timeIntervalSinceNow: Double(i - pages.count) * 86400), width: page.x, height: page.y, edition: 1)
        book.pages.append(info)
        try PageFile.pack(strokes).write(to: folder.appendingPathComponent(info.id.uuidString + ".ink"))
    }
    (book.title, book.at) = (title, at)
    try JSONEncoder.plain.encode(book).write(to: folder.appendingPathComponent("notebook.json"))
    return folder
}

_ = try make(.black, nil, at: 60, (0 ..< 120).map(notes))
// As full as anybody could write it: 988 letters and three shaded places.
let full = (0 ..< 26).flatMap { line(38, row: $0, $0 % 9 == 4 ? .blue : .graphite) } + (0 ..< 3).map { shade([700, first + row * Float(4 + $0 * 6)], [240, 180]) }
_ = try make(.green, "Full", [full, notes(1)])
let broken = try make(.red, "Broken", (0 ..< 6).map(notes))
let inks = try files.contentsOfDirectory(at: broken, includingPropertiesForKeys: nil).filter { $0.pathExtension == "ink" }
try Data(contentsOf: inks[0]).prefix(400).write(to: inks[0]) // cut short
try Data().write(to: inks[1]) // empty
try Data(repeating: 7, count: 5000).write(to: inks[2]) // rubbish
try files.removeItem(at: inks[3]) // gone
let lost = try make(.blue, "Lost list", (0 ..< 3).map(notes))
try Data("{ \"at\" : ".utf8).write(to: lost.appendingPathComponent("notebook.json"))
print("\(full.count) lines on the full page, \(full.reduce(0) { $0 + $1.nodes.count }) points")
