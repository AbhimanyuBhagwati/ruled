import QuartzCore
import UIKit

/// Calls before each refresh of the screen, for as long as there is something to draw.
///
/// It calls as soon as the words of the Pencil for that refresh are in. What is drawn then can be seen two refreshes later;
/// iPadOS lets no app be quicker on most iPads. (UIUpdateLink has two switches for that, `wantsLowLatencyEventDispatch`
/// and `wantsImmediatePresentation`. They are heeded on six models only and do nothing on the others, among them the iPad
/// Pro of 2021. CAMetalDisplayLink with a latency of one frame was measured there too: it needs the same two refreshes.)
final class Pacer {
    /// Whether the pictures of a line go out by themselves, instead of together with everything else on the screen.
    var goesAlone = true

    private let link: UIUpdateLink, layer: CAMetalLayer
    private var calm: DispatchWorkItem?
    private var hurried = false

    /// `work` is given the moment at which its picture will be seen, and says whether there is more to do.
    init(for view: UIView, _ layer: CAMetalLayer, _ work: @escaping (TimeInterval) -> Bool) {
        self.layer = layer
        link = UIUpdateLink(view: view)
        layer.presentsWithTransaction = true
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.addAction(to: .beforeCATransactionCommit) { [weak self] link, info in
            if !work(info.estimatedPresentationTime), self?.hurried != true { link.requiresContinuousUpdates = false }
        }
        link.isEnabled = true
    }

    func wake() { link.requiresContinuousUpdates = true }

    /// On while the Pencil is on the paper, and for a while after: the next letter follows soon.
    func hurry(_ on: Bool) {
        calm?.cancel()
        guard !on else { set(true); return }
        let later = DispatchWorkItem { [weak self] in self?.set(false) }
        calm = later
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: later)
    }

    private func set(_ on: Bool) {
        hurried = on
        layer.presentsWithTransaction = !(on && goesAlone)
        if on { wake() }
    }
}

/// Moves to its aim and comes to rest there without swinging over.
struct Spring {
    var value: CGFloat
    var aim: CGFloat
    var speed: CGFloat = 0
    var quickness: CGFloat

    mutating func step(_ dt: CGFloat) {
        let away = value - aim, c = speed + quickness * away, e = exp(-quickness * dt)
        value = aim + (away + c * dt) * e
        speed = (speed - quickness * c * dt) * e
    }

    func rests(within near: CGFloat) -> Bool { abs(value - aim) < near }
}
