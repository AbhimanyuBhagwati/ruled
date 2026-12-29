import QuartzCore
import UIKit

/// Notes for tuning, in Library/Caches/measure.txt. Off, unless the app is started with `-measure YES`.
///
/// Times are in tenths of a millisecond, places in hundredths of a point. The rows:
///
///     P line way touch start end promised shown   a picture of a line; all but `touch` are counted from the newest touch
///     R line time x y force                       something the Pencil has said
///     G line time (after x y)…                    what iPadOS thinks will come next, counted from `time`
///     C line delay                                how long the true pressure took to arrive
///     D time x y size writing                     a finger or the ball of the hand comes down
///     T time x y size writing                     it wants to turn the page
///     S                                           the start of the app
enum Gauge {
    static let on = true
    private(set) static var line = 0
    /// Every six lines the other way, so that both are measured with the same hand.
    static var goesAlone: Bool { line / 6 % 2 == 0 }

    private static let queue = DispatchQueue(label: "Gauge", qos: .utility)
    private static var room = 8 << 20
    private static let file: FileHandle? = {
        let url = URL.cachesDirectory.appendingPathComponent("measure.txt")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        let f = try? FileHandle(forWritingTo: url)
        room -= Int((try? f?.seekToEnd()) ?? 0)
        return f
    }()

    static func nextLine() { line += 1 }

    static func tell(_ row: @autoclosure @escaping () -> String) {
        guard on else { return }
        queue.async {
            guard let file, room > 0 else { return }
            let data = Data((row() + "\n").utf8)
            room -= data.count
            try? file.write(contentsOf: data)
        }
    }

    private static func t(_ v: Double) -> Int { Int((v * 10000).rounded()) }
    private static func p(_ v: Float) -> Int { Int((v * 100).rounded()) }

    static func heard(_ reports: [Report], expecting next: [Report]) {
        guard on, let last = reports.last else { return }
        let line = line
        for r in reports { tell("R \(line) \(t(r.at)) \(p(r.node.x)) \(p(r.node.y)) \(p(r.node.force * 10))") }
        tell("G \(line) \(t(last.at))" + next.map { " \(t($0.at - last.at)) \(p($0.node.x)) \(p($0.node.y))" }.joined())
    }

    static func corrected(_ at: TimeInterval) {
        guard on else { return }
        let now = CACurrentMediaTime(), line = line
        tell("C \(line) \(t(now - at))")
    }

    static func finger(_ row: String, _ touch: UITouch, in view: UIView, writing: Bool) {
        guard on else { return }
        let at = touch.location(in: view), time = touch.timestamp, size = touch.majorRadius
        tell("\(row) \(t(time)) \(Int(at.x)) \(Int(at.y)) \(Int(size)) \(writing ? 1 : 0)")
    }

    /// Notes a picture and gives back what to call when it is on the screen.
    static func picture(touch: Double, start: Double, promised: Double, alone: Bool) -> (Double) -> Void {
        let end = CACurrentMediaTime(), line = line
        return { shown in tell("P \(line) \(alone ? 1 : 0) \(t(touch)) \(t(start - touch)) \(t(end - touch)) \(t(promised - touch)) \(shown > 0 ? t(shown - touch) : -1)") }
    }

    /// Milliseconds since the app was started.
    static var age: Int {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let t = info.kp_proc.p_starttime
        return Int((Date.now.timeIntervalSince1970 - Double(t.tv_sec) - Double(t.tv_usec) / 1e6) * 1000)
    }
}
