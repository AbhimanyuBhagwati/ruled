import UIKit

/// Takes everything the Apple Pencil says and hands it on at once, without waiting to see whether it is a gesture.
final class PencilGesture: UIGestureRecognizer {
    /// For trying the app without a Pencil: `-finger YES` lets a finger draw.
    static let finger = UserDefaults.standard.bool(forKey: "finger")

    var onDown: ((UITouch) -> Bool)?
    var onMove: (([UITouch], [UITouch]) -> Void)?
    var onCorrect: ((UITouch) -> Void)?
    var onUp: (([UITouch]) -> Void)?
    var onCancel: (() -> Void)?

    private var touch: UITouch?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [(Self.finger ? UITouch.TouchType.direct : .pencil).rawValue as NSNumber]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { Self.finger }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touch == nil, let first = touches.first, onDown?(first) == true else {
            for t in touches where t !== touch { ignore(t, for: event) }
            return
        }
        touch = first
        state = .began
        onMove?(event.coalescedTouches(for: first) ?? [first], event.predictedTouches(for: first) ?? [])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        state = .changed
        onMove?(event.coalescedTouches(for: touch) ?? [touch], event.predictedTouches(for: touch) ?? [])
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        onUp?(event.coalescedTouches(for: touch) ?? [touch])
        self.touch = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        self.touch = nil
        onCancel?()
        state = .cancelled
    }

    /// The pressure comes over the air a little after the place. This is where the true value arrives.
    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        for t in touches { onCorrect?(t) }
    }

    override func reset() {
        super.reset()
        touch = nil
    }
}

extension UITouch {
    /// The page's view of this touch.
    func report(in view: UIView, corner: CGPoint, zoom: CGFloat) -> Report {
        let p = preciseLocation(in: view)
        var node = Node(x: Float((p.x - corner.x) / zoom), y: Float((p.y - corner.y) / zoom), force: 0.22, altitude: 0.95, azimuth: 0.8, time: 0)
        let pencil = type == .pencil
        if pencil {
            node.force = maximumPossibleForce > 0 ? Float(force / maximumPossibleForce) : 0
            node.altitude = Float(altitudeAngle)
            node.azimuth = Float(azimuthAngle(in: view))
        }
        let waits = pencil && !estimatedPropertiesExpectingUpdates.isDisjoint(with: [.force, .altitude, .azimuth, .location])
        return Report(node: node, at: timestamp, key: waits ? estimationUpdateIndex?.intValue : nil)
    }
}
