import XCTest

/// Uses the app the way a person would, with a finger in the place of the Pencil (`-finger YES`): inside the page it
/// writes, at the outer edges it turns.
class Flow: XCTestCase {
    let app = XCUIApplication()
    /// Each test has its own notes.
    var notes = ""

    override func setUp() {
        continueAfterFailure = false
        notes = String(name.filter(\.isLetter).suffix(24)) + String(Int.random(in: 1000 ... 9999))
        start()
    }

    func start(_ more: [String] = []) {
        app.launchArguments = ["-finger", "YES", "-notes", notes] + more
        app.launch()
        XCTAssertTrue(page.waitForExistence(timeout: 20), "The app does not open on a page")
    }

    var page: XCUIElement { app.descendants(matching: .any)["page"].firstMatch }
    func thing(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    var lines: Int { Int((page.value as? String ?? "").prefix { $0.isNumber }) ?? -1 }

    func expect(_ what: String, _ seconds: TimeInterval = 6, _ test: () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let end = Date().addingTimeInterval(seconds)
        while !test() {
            guard Date() < end else {
                XCTFail("\(what); now: \(page.exists ? page.label + ", " + String(describing: page.value ?? "") : "no page")", file: file, line: line)
                return
            }
            usleep(80_000)
        }
    }

    /// Draws a line between two places, given as shares of the screen.
    func write(_ from: CGVector, _ to: CGVector) {
        app.coordinate(withNormalizedOffset: from).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: to), withVelocity: .fast, thenHoldForDuration: 0)
    }

    func swipe(_ from: CGVector, _ to: CGVector) {
        app.coordinate(withNormalizedOffset: from).press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: to), withVelocity: 2200, thenHoldForDuration: 0)
    }

    /// While somebody writes, fingers do nothing, and for a moment after.
    private func rest() { usleep(450_000) }
    func next() { rest(); swipe(.init(dx: 0.985, dy: 0.7), .init(dx: 0.2, dy: 0.7)) }
    func back() { rest(); swipe(.init(dx: 0.01, dy: 0.12), .init(dx: 0.85, dy: 0.12)) }

    func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
