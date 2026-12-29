import XCTest

/// Opens notebooks that lie ready in the app (`-notes demo`, see Tools/demo.sh): a thick one, a full page, damaged files.
final class OldNotebooks: XCTestCase {
    private let app = XCUIApplication()
    private var page: XCUIElement { app.descendants(matching: .any)["page"].firstMatch }
    private func thing(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var zoom: Int { (page.value as? String ?? "").components(separatedBy: "enlarged to ").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } ?? 100 }
    private var lines: Int { Int((page.value as? String ?? "").prefix { $0.isNumber }) ?? -1 }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["-finger", "YES", "-notes", "demo"]
        app.launch()
        XCTAssertTrue(page.waitForExistence(timeout: 20))
        try XCTSkipIf(page.label == "Page 1 of 1" && lines == 0, "The notebooks are not there. Tools/demo.sh puts them in.")
    }

    private func open(_ name: String) {
        if page.exists { thing("Notebooks").tap() }
        XCTAssertTrue(thing("new").waitForExistence(timeout: 6))
        usleep(900_000)
        let cover = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'cover' AND label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(cover.exists, "\(name) is not on the shelf")
        cover.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 6))
    }

    func testThickAndFull() {
        open("Notebook, 120")
        XCTAssertEqual(page.label, "Page 61 of 120", "It does not open at the page one was on")
        keep("thick")
        thing("All pages").tap()
        XCTAssertTrue(thing("page.61").waitForExistence(timeout: 6))
        sleep(1)
        keep("thick all")
        for _ in 0 ..< 16 where !(thing("page.120").exists && thing("page.120").isHittable) { app.swipeUp(velocity: .fast) }
        sleep(1)
        keep("thick end")
        thing("page.120").tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertEqual(page.label, "Page 120 of 120")

        // The full one: a line more, and the last one back.
        open("Full")
        XCTAssertEqual(lines, 991)
        keep("full")
        app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.93)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.7, dy: 0.93)))
        usleep(300_000)
        XCTAssertEqual(lines, 992)
        thing("undo").tap()
        usleep(300_000)
        XCTAssertEqual(lines, 991)
    }

    /// With fingers that only move the page, as on a real iPad.
    func testHoldingThePageCloser() {
        app.launchArguments = ["-notes", "demo"]
        app.launch()
        open("Full")
        XCTAssertEqual(lines, 991)
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.4)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.52, dy: 0.6)))
        XCTAssertEqual(lines, 991, "A finger has written")
        let middle = CGPoint(x: app.frame.midX, y: app.frame.midY)
        Fingers.pinch(at: middle, from: 150, to: 450)
        sleep(1)
        keep("near")
        let near = zoom
        // iPadOS follows two fingers only after they have moved a little: 218 % here, with or without the app's own gestures.
        XCTAssertGreaterThan(near, 200, "Two fingers three times as far apart make the page only \(near) % large")
        app.coordinate(withNormalizedOffset: .init(dx: 0.8, dy: 0.7)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.3)), withVelocity: 900, thenHoldForDuration: 0.3)
        sleep(1)
        keep("near moved")
        XCTAssertEqual(page.label, "Page 1 of 2", "Moving a large page has turned it")
        // At its right end the next pull turns it.
        for _ in 0 ..< 6 where page.label == "Page 1 of 2" { app.swipeLeft(velocity: .fast); usleep(900_000) }
        XCTAssertEqual(page.label, "Page 2 of 2", "A large page cannot be turned at its end")
        keep("near turned")
        XCTAssertEqual(zoom, near, "The next page is not as near as the last")
        Fingers.pinch(at: middle, from: 520, to: 90)
        sleep(1)
        keep("far again")
        XCTAssertEqual(zoom, 100)
        // Two fingers tapping take nothing back that was not drawn just now.
        Fingers.move([[CGPoint(x: 400, y: 700)], [CGPoint(x: 520, y: 660)]], seconds: 0.02, rest: 0.03)
        usleep(400_000)
        app.swipeRight(velocity: .fast)
        usleep(1_200_000)
        XCTAssertEqual(page.label, "Page 1 of 2")
        XCTAssertEqual(lines, 991)
    }

    /// Everything once, several times over. Only for Tools/memory.sh, which reads after each round how much memory the app
    /// holds.
    func testRounds() throws {
        guard let rounds = ProcessInfo.processInfo.environment["ROUNDS"].flatMap(Int.init) else { throw XCTSkip("Only for Tools/memory.sh") }
        for round in 1 ... rounds {
            open("Notebook, 120")
            thing("All pages").tap()
            XCTAssertTrue(thing("page.61").waitForExistence(timeout: 6))
            app.swipeUp(velocity: .fast)
            app.swipeDown(velocity: .fast)
            usleep(500_000)
            thing("Done").firstMatch.tap()
            XCTAssertTrue(page.waitForExistence(timeout: 5))
            open("Full")
            Fingers.move([[CGPoint(x: 250, y: 1290), CGPoint(x: 600, y: 1300)]], seconds: 0.2, rest: 0.02)
            thing("undo").tap()
            thing("Notebooks").tap()
            XCTAssertTrue(thing("new").waitForExistence(timeout: 6))
            usleep(900_000)
            app.descendants(matching: .any).matching(identifier: "label").firstMatch.tap()
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
            usleep(600_000)
            app.buttons["Done"].tap()
            usleep(900_000)
            print("ROUND \(round) \(Int(Date().timeIntervalSince1970))")
            usleep(1_600_000)
        }
    }

    func testDamaged() {
        // The list of pages was lost; the pages were not.
        open("Notebook, 3")
        XCTAssertEqual(page.label, "Page 1 of 3")
        XCTAssertGreaterThan(lines, 10)

        // Four of six files are broken or gone. The others are there, and none is written over.
        open("Broken")
        XCTAssertTrue(page.label.hasSuffix("of 6"), page.label)
        thing("All pages").tap()
        sleep(2)
        keep("broken all")
        thing("page.6").tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5))
    }
}
