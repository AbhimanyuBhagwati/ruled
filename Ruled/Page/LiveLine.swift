import Foundation
import simd

/// What the screen says about the Pencil at one moment.
struct Report {
    var node: Node
    /// When it was, on the clock of the system.
    var at: TimeInterval
    /// Set while the pressure is a guess. The true value follows a few milliseconds later under this number.
    var key: Int?
}

/// The line that is being drawn right now.
///
/// Three parts of it are kept apart: what is certain has gone into the page and is never touched again; what was
/// reported but still waits for its true pressure; and what the system expects to come next. The last two are drawn
/// afresh for every picture on the screen, so the line reaches the tip at once and is right a moment later.
struct LiveLine {
    /// How long a report waits for its true pressure.
    static let patience: TimeInterval = 0.045

    let tool: Tool
    let grade: Grade
    let seed: UInt32
    let began: TimeInterval
    private var track: Track
    private var steady = Steady()
    private var waiting: [Report] = []
    private var expected: [Report] = []
    private(set) var nodes: [Node] = []

    init(tool: Tool, grade: Grade, at time: TimeInterval) {
        self.tool = tool
        self.grade = grade
        seed = .random(in: 1 ... .max)
        began = time
        track = Track(lead: Lead(tool, grade), seed: seed)
    }

    /// The newest moment that was really reported.
    var newest: TimeInterval { waiting.last?.at ?? lastSettled }
    private var lastSettled: TimeInterval = 0

    var length: Float { track.travelled }
    var stroke: Stroke { Stroke(tool: tool, grade: grade, seed: seed, nodes: nodes) }

    mutating func add(_ reports: [Report], expecting next: [Report]) {
        waiting += reports.map(timed)
        expected = next.map(timed)
    }

    private func timed(_ r: Report) -> Report {
        var r = r
        r.node.time = Float(r.at - began)
        return r
    }

    /// The true pressure of an earlier report has come.
    mutating func correct(_ key: Int, _ edit: (inout Node) -> Void) {
        guard let i = waiting.firstIndex(where: { $0.key == key }) else { return }
        edit(&waiting[i].node)
        Gauge.corrected(waiting[i].at)
        waiting[i].key = nil
    }

    /// Moves what has become certain into the line and gives back its dabs.
    mutating func settle(now: TimeInterval) -> [Dab] {
        var dabs: [Dab] = []
        var n = 0
        while n < waiting.count, waiting[n].key == nil || now - waiting[n].at > Self.patience {
            lastSettled = waiting[n].at
            if let node = steady.add(waiting[n].node) { take(node, &dabs) }
            n += 1
        }
        waiting.removeFirst(n)
        return dabs
    }

    /// The end of the line as it should be seen at `moment`, when the picture comes on the screen.
    func tail(at moment: TimeInterval) -> [Dab] {
        var steady = steady, ahead: [Node] = []
        for report in waiting { if let node = steady.add(report.node) { ahead.append(node) } }
        var last = waiting.last
        for next in expected {
            if next.at <= moment {
                if let node = steady.add(next.node) { ahead.append(node) }
                last = next
            } else {
                // The picture comes between two guesses: go only as far as the lead will be by then.
                if let last, next.at > last.at, moment > last.at {
                    let part = Node.between(last.node, next.node, Float((moment - last.at) / (next.at - last.at)))
                    if let node = steady.add(part) { ahead.append(node) }
                }
                break
            }
        }
        if let rest = steady.pending { ahead.append(rest) }
        return track.tail(ahead)
    }

    /// The Pencil was lifted: everything that is left becomes certain.
    mutating func finish() -> [Dab] {
        expected = []
        var dabs = settle(now: .infinity)
        if let rest = steady.end() { take(rest, &dabs) }
        track.finish(into: &dabs)
        return dabs
    }

    private mutating func take(_ node: Node, _ dabs: inout [Dab]) {
        nodes.append(node)
        track.add(node, into: &dabs)
    }
}
