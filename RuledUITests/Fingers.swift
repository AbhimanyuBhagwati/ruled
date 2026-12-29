import XCTest

/// Several fingers at once, each on its own way. XCTest itself only offers a pinch whose places it chooses; these are the
/// parts it is made of. They are not public, so this is for tests only.
enum Fingers {
    private static func make(_ name: String) -> NSObject.Type { NSClassFromString(name) as! NSObject.Type }
    private static func call<T>(_ on: AnyObject, _ selector: Selector, as type: T.Type) -> T {
        unsafeBitCast((on as! NSObject).method(for: selector), to: type)
    }

    /// `ways`: for every finger the points it passes, in points of the screen, evenly spread over the time.
    static func move(_ ways: [[CGPoint]], seconds: Double, rest: Double = 0.12, lying: Int = 1) {
        typealias NewRecord = @convention(c) (AnyObject, Selector, NSString, Int) -> Unmanaged<NSObject>
        typealias NewPath = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Unmanaged<NSObject>
        typealias Move = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Void
        typealias Lift = @convention(c) (AnyObject, Selector, Double) -> Void
        let alloc = NSSelectorFromString("alloc")
        let recordInit = NSSelectorFromString("initWithName:interfaceOrientation:"), pathInit = NSSelectorFromString("initForTouchAtPoint:offset:")
        let moveTo = NSSelectorFromString("moveToPoint:atOffset:"), lift = NSSelectorFromString("liftUpAtOffset:")

        let empty = make("XCSynthesizedEventRecord").perform(alloc).takeUnretainedValue()
        let record = call(empty, recordInit, as: NewRecord.self)(empty, recordInit, "fingers", lying).takeUnretainedValue()
        for way in ways {
            let blank = make("XCPointerEventPath").perform(alloc).takeUnretainedValue()
            let path = call(blank, pathInit, as: NewPath.self)(blank, pathInit, way[0], 0).takeUnretainedValue()
            // A finger reports its place 60 times a second.
            let steps = max(Int(seconds * 60), way.count - 1)
            if way.count > 1 {
                for s in 1 ... steps {
                    let along = Double(s) / Double(steps) * Double(way.count - 1), i = min(Int(along), way.count - 2), f = along - Double(i)
                    let p = CGPoint(x: way[i].x + (way[i + 1].x - way[i].x) * f, y: way[i].y + (way[i + 1].y - way[i].y) * f)
                    call(path, moveTo, as: Move.self)(path, moveTo, p, 0.03 + seconds * Double(s) / Double(steps))
                }
            }
            call(path, lift, as: Lift.self)(path, lift, 0.03 + seconds + rest)
            _ = record.perform(NSSelectorFromString("addPointerEventPath:"), with: path)
        }
        let done = XCTestExpectation(description: "The fingers are up again")
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (Bool, NSError?) -> Void) -> Bool
        let synthesizer = XCUIDevice.shared.perform(NSSelectorFromString("eventSynthesizer")).takeUnretainedValue()
        let send = NSSelectorFromString("synthesizeEvent:completion:")
        _ = call(synthesizer, send, as: Send.self)(synthesizer, send, record) { _, error in
            if let error { XCTFail("The fingers could not be moved: \(error)") }
            done.fulfill()
        }
        XCTWaiter().wait(for: [done], timeout: seconds + 10)
    }

    /// Two fingers around a point, first `from` apart, then `to`, along a line in the given direction.
    static func pinch(at c: CGPoint, from: CGFloat, to: CGFloat, along angle: CGFloat = 0.6, seconds: Double = 0.45) {
        let d = CGPoint(x: cos(angle) / 2, y: -sin(angle) / 2)
        func way(_ s: CGFloat) -> [CGPoint] { [CGPoint(x: c.x + d.x * from * s, y: c.y + d.y * from * s), CGPoint(x: c.x + d.x * to * s, y: c.y + d.y * to * s)] }
        move([way(1), way(-1)], seconds: seconds)
    }
}
