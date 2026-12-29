import Foundation
import simd

/// One touch of the lead on the paper: an oval that leaves a little pigment. A line is many of them in a row.
/// The layout is shared with the shader (`Dab` in InkShaders.swift).
struct Dab {
    var at: SIMD2<Float>
    /// The long half-axis of the oval.
    var axis: SIMD2<Float>
    /// Half the oval's width across that axis.
    var width: Float
    /// How much is left behind, 0…1.
    var dose: Float
    /// Where on the lead's uneven surface this touch falls.
    var grain: Float
    var tool: UInt32
}

/// The shape and softness of what is in the hand. Lengths are in points of the page; 132 of them make an inch.
struct Lead {
    /// Raised whenever a lead changes; `init` still knows the older ones.
    static let newest: UInt16 = 1

    let tool: Tool
    /// Half the width of a line drawn with an upright pencil at an ordinary pressure.
    var radius: Float
    /// The lead lying on its side: half its length and half its width.
    var side: SIMD2<Float>
    /// How much it leaves for the pressure put on it.
    var flow: Float
    /// The share of that which is left when the lead lies on its side and the pressure is spread out.
    var sideFlow: Float
    /// How unevenly it crumbles.
    var crumble: Float
    /// Its width at no pressure, and how much wider it gets when pressed, as shares of `radius`.
    var rest: Float = 0.80
    var swell: Float = 0.9

    init(_ tool: Tool, _ grade: Grade, _ make: UInt16 = newest) {
        self.tool = tool
        switch tool {
        case .graphite:
            switch grade {
            case .fine: (radius, side, flow, sideFlow) = (0.98, [10, 2.0], 6.0, 0.36)
            case .medium: (radius, side, flow, sideFlow) = (1.38, [13, 2.6], 7.4, 0.36)
            case .broad: (radius, side, flow, sideFlow) = (2.25, [17, 4.0], 8.4, 0.42)
            }
            crumble = 0.16
        case .blue, .red:
            (radius, side, flow, sideFlow, crumble) = (1.55, [14, 3.0], 7.0, 0.38, 0.18)
        case .yellow:
            (radius, side, flow, sideFlow, crumble) = (8.5, [17, 8.5], 4.6, 0.90, 0.08)
        case .eraser:
            (radius, side, flow, sideFlow, crumble) = (10, [20, 11], 46, 0.9, 0)
            // Rubber gives way: a light touch takes out one letter, a firm one a word.
            if make >= 1 { (radius, side, rest, swell) = (12, [24, 15], 0.70, 3.4) }
        }
    }

    /// 0 while the pencil is held for writing, 1 when it lies on its side for shading.
    static func lean(_ altitude: Float) -> Float {
        let t = simd_clamp((0.74 - altitude) / (0.74 - 0.40), 0, 1) // 42° … 23°
        return t * t * (3 - 2 * t)
    }
}

/// Follows a line and sets down its dabs at even distances. Fed with the same nodes it always gives the same dabs,
/// whether they come one by one under the hand or all at once when a page is opened.
///
/// The way from node to node is a uniform cubic B-spline. It is certain only up to the last node but one; `tail` draws
/// the rest, and whatever the system guesses will come next, without remembering it.
struct Track {
    let lead: Lead
    private let phase: Float
    private var a = Node.zero, b = Node.zero, c = Node.zero
    private(set) var count = 0
    private var last = Node.zero
    private var toNext: Float = 0
    /// How far the lead has travelled.
    private(set) var travelled: Float = 0
    private var hardest: Float = 0

    init(lead: Lead, seed: UInt32) {
        self.lead = lead
        phase = Float(seed % 65536) / 16
    }

    mutating func add(_ node: Node, into dabs: inout [Dab]) {
        hardest = max(hardest, node.force)
        if count == 0 {
            (a, b, c, last) = (node, node, node, node)
        } else {
            walk(a, b, c, node, into: &dabs)
            (a, b, c) = (b, c, node)
        }
        count += 1
    }

    /// Runs the line out to its last node.
    mutating func finish(into dabs: inout [Dab]) {
        guard count > 0 else { return }
        let end = c
        for _ in 0 ..< 2 {
            walk(a, b, c, end, into: &dabs)
            (a, b, c) = (b, c, end)
        }
        // A full stop or the dot of an i: the lead was set down and hardly moved.
        if travelled < lead.radius {
            var dot = end
            dot.force = max(hardest, 0.10)
            dabs.append(dab(dot, step: nil, heading: nil))
        }
    }

    /// The part of the line that is not certain yet, with the nodes that are expected next.
    func tail(_ expected: some Sequence<Node>) -> [Dab] {
        var ahead = self
        var out: [Dab] = []
        for node in expected { ahead.add(node, into: &out) }
        ahead.finish(into: &out)
        return out
    }

    // MARK: -

    private mutating func walk(_ p0: Node, _ p1: Node, _ p2: Node, _ p3: Node, into dabs: inout [Dab]) {
        let chord = simd_distance(p1.at, p2.at) + 0.5 * (simd_distance(p0.at, p1.at) + simd_distance(p2.at, p3.at))
        let pieces = min(max(Int(chord / 1.2), 2), 48)
        for i in 1 ... pieces {
            let next = Node.blend(p0, p1, p2, p3, Float(i) / Float(pieces))
            let way = next.at - last.at
            let length = simd_length(way)
            if length > 1e-5 {
                let heading = way / length
                var done: Float = 0
                while toNext <= length - done {
                    done += toNext
                    let here = Node.between(last, next, done / length)
                    travelled += toNext
                    let step = spacing(here)
                    dabs.append(dab(here, step: step, heading: heading))
                    toNext = step
                }
                travelled += length - done
                toNext -= length - done
            }
            last = next
        }
    }

    private func shape(_ node: Node) -> (lean: Float, long: Float, wide: Float) {
        let lean = Lead.lean(node.altitude)
        let press = lead.rest + lead.swell * node.force
        let r = lead.radius * press
        return (lean, simd_mix(r, lead.side.x * (0.85 + 0.4 * node.force), lean), simd_mix(r, lead.side.y * press, lean))
    }

    private func spacing(_ node: Node) -> Float {
        max(shape(node).wide * 0.2, 0.16)
    }

    private func dab(_ node: Node, step: Float?, heading: SIMD2<Float>?) -> Dab {
        let (lean, long, wide) = shape(node)
        let u = SIMD2(cos(node.azimuth), sin(node.azimuth))
        // Pressed lightly a pencil still marks; the curve lifts the quiet end a little.
        let press = pow(max(node.force, 0.004), 0.92)
        let load = lead.flow * press * simd_mix(1, lead.sideFlow, lean)
        var dose: Float
        if let step, let heading {
            // How long the oval is in the direction it moves. Along its length it goes over the same spot more often,
            // and the line grows darker, though not as much as the sum would have it.
            let along = simd_dot(heading, u), across = 1 - along * along
            let reach = 1 / sqrt(along * along / (long * long) + across / (wide * wide))
            dose = load * step / (1.5 * pow(reach, 0.55) * pow(wide, 0.45))
        } else {
            dose = load * 1.8
        }
        dose *= 1 + lead.crumble * (2 * noise(travelled * 0.31 + phase) - 1 + 0.7 * (2 * noise(travelled * 1.9 + phase * 3) - 1))
        // The side of the lead touches from its tip up towards the wood, so the mark lies on the hand's side of the tip.
        let at = node.at + u * (lean * long * 0.62)
        // A dot is a little rounder than the line: the tip turns where it stands.
        let size: Float = step == nil ? 1.2 : 1
        return Dab(at: at, axis: u * long * size, width: wide * size, dose: 1 - exp(-max(dose, 0)), grain: phase, tool: UInt32(lead.tool.rawValue))
    }
}

extension Node {
    static let zero = Node(x: 0, y: 0, force: 0, altitude: .pi / 2, azimuth: 0, time: 0)

    static func between(_ p: Node, _ q: Node, _ t: Float) -> Node {
        Node(x: simd_mix(p.x, q.x, t), y: simd_mix(p.y, q.y, t), force: simd_mix(p.force, q.force, t),
             altitude: simd_mix(p.altitude, q.altitude, t), azimuth: p.azimuth + turn(from: p.azimuth, to: q.azimuth) * t,
             time: simd_mix(p.time, q.time, t))
    }

    /// A point on the uniform cubic B-spline of four nodes.
    static func blend(_ p0: Node, _ p1: Node, _ p2: Node, _ p3: Node, _ t: Float) -> Node {
        let s = 1 - t, t2 = t * t, t3 = t2 * t
        let w = SIMD4(s * s * s, 3 * t3 - 6 * t2 + 4, -3 * t3 + 3 * t2 + 3 * t + 1, t3) / 6
        func mix(_ part: (Node) -> Float) -> Float { simd_dot(w, SIMD4(part(p0), part(p1), part(p2), part(p3))) }
        // Angles are added as turns from the second node, so that the step from 359° to 1° is a small one.
        let turns = SIMD4(turn(from: p1.azimuth, to: p0.azimuth), 0, turn(from: p1.azimuth, to: p2.azimuth), turn(from: p1.azimuth, to: p3.azimuth))
        return Node(x: mix(\.x), y: mix(\.y), force: mix(\.force), altitude: mix(\.altitude),
                    azimuth: p1.azimuth + simd_dot(w, turns), time: mix(\.time))
    }

    static func turn(from a: Float, to b: Float) -> Float {
        let d = (b - a).remainder(dividingBy: 2 * .pi)
        return d
    }
}

/// Smooth noise along a line, 0…1.
func noise(_ x: Float) -> Float {
    let i = floor(x), f = x - i
    func hash(_ n: Float) -> Float {
        var h = UInt32(bitPattern: Int32(truncatingIfNeeded: Int(n))) &* 0x9E37_79B1
        h ^= h >> 15
        h &*= 0x85EB_CA77
        h ^= h >> 13
        return Float(h & 0xFFFF) / 65535
    }
    return simd_mix(hash(i), hash(i + 1), f * f * (3 - 2 * f))
}

/// Turns what the sensor reports into the nodes of a line. The Pencil reports 240 times a second; when it moves slowly
/// the reports lie so close together that their small errors would show as a tremble. They are gathered until the lead
/// has moved a little, and the average of the gathering becomes the node.
struct Steady {
    static let step: Float = 0.42

    private var sum = Node(x: 0, y: 0, force: 0, altitude: 0, azimuth: 0, time: 0)
    private var direction = SIMD2<Float>.zero
    private var weight: Float = 0
    private var from: SIMD2<Float>?

    /// The gathering that is not a node yet.
    var pending: Node? { weight > 0 ? average : nil }

    private var average: Node {
        let k = 1 / weight
        return Node(x: sum.x * k, y: sum.y * k, force: sum.force * k, altitude: sum.altitude * k,
                    azimuth: atan2(direction.y, direction.x), time: sum.time * k)
    }

    mutating func add(_ s: Node) -> Node? {
        sum.x += s.x; sum.y += s.y; sum.force += s.force; sum.altitude += s.altitude; sum.time += s.time
        direction += SIMD2(cos(s.azimuth), sin(s.azimuth))
        weight += 1
        guard let from else {
            // The first report starts the line where the tip came down.
            self.from = s.at
            defer { clear() }
            return average
        }
        guard simd_distance(from, s.at) >= Self.step else { return nil }
        self.from = s.at
        defer { clear() }
        return average
    }

    /// What is left over when the pencil is lifted.
    mutating func end() -> Node? {
        defer { clear() }
        return pending
    }

    private mutating func clear() {
        sum = .init(x: 0, y: 0, force: 0, altitude: 0, azimuth: 0, time: 0)
        direction = .zero
        weight = 0
    }
}
