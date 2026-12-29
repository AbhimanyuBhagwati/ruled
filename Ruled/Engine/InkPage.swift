import Foundation
import Metal
import simd

/// A page in use: its lines, ready to be drawn, and what can be taken back.
final class InkPage {
    let info: PageInfo
    private(set) var strokes: [Stroke] = []
    /// Raised with every change, so that a save knows whether there is something to save.
    private(set) var edition = 0

    private let pile: DabPile
    private var marks: [Mark] = []
    private var done: [Change] = []
    private var undone: [Change] = []

    private struct Mark {
        var range: Range<Int>
        var box: Box
        var erases: Bool
    }

    private enum Change {
        case drew(Stroke)
        case cleared([Stroke])
    }

    init(info: PageInfo, strokes: [Stroke], device: MTLDevice) {
        self.info = info
        self.strokes = strokes
        // The dabs of a full page are worked out on all cores at once.
        var parts = [[Dab]](repeating: [], count: strokes.count)
        parts.withUnsafeMutableBufferPointer { out in
            let out = UncheckedBox(out)
            DispatchQueue.concurrentPerform(iterations: strokes.count) { i in out.value[i] = strokes[i].dabs() }
        }
        pile = DabPile(device, room: max(parts.reduce(0) { $0 + $1.count } * 5 / 4, 8192))
        for (stroke, dabs) in zip(strokes, parts) { place(stroke, dabs) }
    }

    var size: SIMD2<Float> { info.size }
    var whole: Box { Box(low: .zero, high: size) }
    var isBlank: Bool { strokes.isEmpty }
    var canUndo: Bool { !done.isEmpty }
    var canRedo: Bool { !undone.isEmpty }

    private func place(_ stroke: Stroke, _ dabs: [Dab]) {
        marks.append(Mark(range: pile.add(dabs), box: Box(around: dabs), erases: stroke.tool.isEraser))
    }

    // MARK: Drawing

    /// Everything on the page, or only what touches a part of it. Neighbours made with the same kind of tool go together.
    func runs(in part: Box? = nil) -> [InkEngine.Run] {
        var out: [InkEngine.Run] = []
        for mark in marks {
            if let part, !part.meets(mark.box) { continue }
            if let last = out.last, last.erases == mark.erases, last.range.upperBound == mark.range.lowerBound {
                out[out.count - 1].range = last.range.lowerBound ..< mark.range.upperBound
            } else {
                out.append(.init(buffer: pile.buffer, range: mark.range, erases: mark.erases))
            }
        }
        return out
    }

    // MARK: The line under the hand

    private var open: (from: Int, box: Box, erases: Bool)?

    func beginLine(_ tool: Tool) {
        open = (pile.count, .empty, tool.isEraser)
    }

    /// Adds dabs to the line under the hand and gives back the run to draw.
    func extendLine(_ dabs: [Dab]) -> InkEngine.Run? {
        guard open != nil, !dabs.isEmpty else { return nil }
        let range = pile.add(dabs)
        open!.box.add(Box(around: dabs))
        return .init(buffer: pile.buffer, range: range, erases: open!.erases)
    }

    /// The line is finished and belongs to the page.
    func endLine(_ stroke: Stroke) {
        guard let line = open else { return }
        open = nil
        marks.append(Mark(range: line.from ..< pile.count, box: line.box, erases: line.erases))
        strokes.append(stroke)
        done.append(.drew(stroke))
        undone = []
        edition += 1
    }

    /// The line was a mistake, a resting palm for example. Gives back the part of the page to draw again.
    func dropLine() -> Box? {
        defer { open = nil }
        guard let line = open, !line.box.isEmpty else { return nil }
        return line.box
    }

    // MARK: Taking back

    /// Takes the last change back and says which part of the page it touched.
    func undo() -> Box? {
        guard let change = done.popLast() else { return nil }
        undone.append(change)
        edition += 1
        switch change {
        case .drew:
            strokes.removeLast()
            return marks.removeLast().box
        case .cleared(let before):
            for stroke in before { strokes.append(stroke); place(stroke, stroke.dabs()) }
            return whole
        }
    }

    func redo() -> Box? {
        guard let change = undone.popLast() else { return nil }
        done.append(change)
        edition += 1
        switch change {
        case .drew(let stroke):
            strokes.append(stroke)
            place(stroke, stroke.dabs())
            return marks.last?.box
        case .cleared:
            strokes = []
            marks = []
            return whole
        }
    }

    func clear() -> Box? {
        guard !strokes.isEmpty else { return nil }
        done.append(.cleared(strokes))
        undone = []
        strokes = []
        marks = []
        edition += 1
        return whole
    }
}

struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
