import Foundation
import simd

/// What the hand can pick up. The first four leave a pigment on the paper, the last takes it off again.
enum Tool: UInt8, CaseIterable, Codable {
    case graphite, blue, red, yellow, eraser

    var isEraser: Bool { self == .eraser }
}

/// How thick and soft the graphite lead is. The coloured pencils and the eraser come in one size.
enum Grade: UInt8, CaseIterable, Codable {
    case fine, medium, broad
}

/// One moment of a line: where the lead was (in points of the page), how hard it was pressed (0…1 of what the
/// Pencil can feel) and how it was held.
struct Node: Equatable {
    var x: Float
    var y: Float
    var force: Float
    /// Radians between the Pencil and the paper. Upright is π/2, lying flat is 0.
    var altitude: Float
    /// The direction in which the Pencil leans.
    var azimuth: Float
    /// Seconds since the line began.
    var time: Float

    var at: SIMD2<Float> {
        get { SIMD2(x, y) }
        set { x = newValue.x; y = newValue.y }
    }
}

/// One line drawn, or one rub with the eraser. A page is a list of these, in the order they were made.
struct Stroke: Identifiable, Equatable {
    let id: UUID
    let tool: Tool
    let grade: Grade
    /// Decides how the lead crumbles along this line, so that the line looks the same every time it is drawn.
    let seed: UInt32
    /// Which make of the lead it was drawn with. When a lead is made better, the old pages keep the look they had.
    let make: UInt16
    var nodes: [Node]

    init(id: UUID = UUID(), tool: Tool, grade: Grade = .medium, seed: UInt32 = .random(in: 1 ... .max), make: UInt16 = Lead.newest, nodes: [Node] = []) {
        self.id = id
        self.tool = tool
        self.grade = grade
        self.seed = seed
        self.make = make
        self.nodes = nodes
    }

    /// The line as the marks that make it up.
    func dabs() -> [Dab] {
        var track = Track(lead: Lead(tool, grade, make), seed: seed)
        var out: [Dab] = []
        out.reserveCapacity(nodes.count * 6)
        for node in nodes { track.add(node, into: &out) }
        track.finish(into: &out)
        return out
    }
}

/// A box on the page, in points.
struct Box: Equatable {
    var low: SIMD2<Float>
    var high: SIMD2<Float>

    static let empty = Box(low: .init(repeating: .infinity), high: .init(repeating: -.infinity))

    var isEmpty: Bool { !(low.x < high.x && low.y < high.y) }

    init(low: SIMD2<Float>, high: SIMD2<Float>) {
        self.low = low
        self.high = high
    }

    init(around dabs: some Sequence<Dab>) {
        self = .empty
        for dab in dabs { add(dab) }
    }

    mutating func add(_ dab: Dab) {
        let reach = SIMD2<Float>(repeating: max(simd_length(dab.axis), dab.width))
        low = simd_min(low, dab.at - reach)
        high = simd_max(high, dab.at + reach)
    }

    mutating func add(_ other: Box) {
        guard !other.isEmpty else { return }
        low = simd_min(low, other.low)
        high = simd_max(high, other.high)
    }

    func meets(_ other: Box) -> Bool {
        low.x < other.high.x && other.low.x < high.x && low.y < other.high.y && other.low.y < high.y
    }

    func grown(by margin: Float) -> Box {
        Box(low: low - margin, high: high + margin)
    }

    func cut(to other: Box) -> Box {
        Box(low: simd_max(low, other.low), high: simd_min(high, other.high))
    }
}
