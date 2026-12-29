import XCTest

final class WritingFlows: Flow {
    func testWritingUndoingAndKeeping() {
        XCTAssertEqual(page.label, "Page 1 of 1")
        XCTAssertEqual(lines, 0)
        XCTAssertFalse(thing("undo").isEnabled)
        for i in 0 ..< 4 { write(.init(dx: 0.3, dy: 0.2 + 0.05 * Double(i)), .init(dx: 0.7, dy: 0.22 + 0.05 * Double(i))) }
        expect("Four lines are on the page") { lines == 4 }
        thing("undo").tap()
        expect("One is taken back") { lines == 3 }
        thing("undo").tap()
        expect("Two are taken back") { lines == 2 }
        thing("redo").tap()
        expect("One is back again") { lines == 3 }
        write(.init(dx: 0.3, dy: 0.6), .init(dx: 0.6, dy: 0.62))
        expect("A new line ends what could be brought back") { lines == 4 && !thing("redo").isEnabled }
        keep("written")
        // Closed without a warning, a second after the last line.
        sleep(1)
        app.terminate()
        start()
        expect("The lines are still there") { lines == 4 }
        keep("again")
    }

    func testLeavingRightAfterALineKeepsIt() {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        XCUIDevice.shared.press(.home)
        app.terminate()
        start()
        expect("The line was kept") { lines == 1 }
    }

    func testTurningPages() {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        next()
        expect("The second page") { page.label == "Page 2 of 2" && lines == 0 }
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        write(.init(dx: 0.3, dy: 0.4), .init(dx: 0.7, dy: 0.4))
        next()
        expect("The third page") { page.label == "Page 3 of 3" && lines == 0 }
        back()
        expect("Back on the second") { page.label == "Page 2 of 3" && lines == 2 }
        back()
        expect("Back on the first") { page.label == "Page 1 of 3" && lines == 1 }
        // There is nothing before the first page.
        back()
        expect("Still the first") { page.label == "Page 1 of 3" }
        // Half a turn is not a turn.
        app.coordinate(withNormalizedOffset: .init(dx: 0.985, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.7)), withVelocity: .slow, thenHoldForDuration: 0.4)
        usleep(900_000)
        XCTAssertEqual(page.label, "Page 1 of 3")
        // One right after the other, faster than the pages can lie down.
        next(); next()
        expect("Two at once") { page.label == "Page 3 of 3" }
        app.terminate()
        start()
        expect("It opens where it was left") { page.label == "Page 3 of 3" }
    }

    func testWritingWhileThePageIsStillTurning() {
        next()
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        expect("The line is on the new page") { page.label == "Page 2 of 2" && lines == 1 }
        back()
        expect("And not on the old one") { page.label.hasPrefix("Page 1") && lines == 0 }
    }

    func testToolsAndLeads() {
        for t in ["blue", "red", "yellow", "eraser", "graphite"] {
            thing("tool.\(t)").tap()
            expect("\(t) is in use") { thing("tool.\(t)").isSelected }
            write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.34))
        }
        expect("Each left a line") { lines == 5 }
        thing("tool.graphite").tap()
        XCTAssertTrue(thing("grade.broad").waitForExistence(timeout: 3))
        keep("leads")
        thing("grade.broad").tap()
        write(.init(dx: 0.3, dy: 0.5), .init(dx: 0.7, dy: 0.5))
        expect("A broad line") { lines == 6 }
        thing("tool.graphite").tap()
        XCTAssertTrue(thing("grade.broad").waitForExistence(timeout: 3))
        XCTAssertTrue(thing("grade.broad").isSelected)
        thing("grade.medium").tap()
        keep("tools")
    }

    /// The left margin is for numbers and small signs, also where the tools happen to be.
    func testWritingWhereTheToolsAre() {
        thing("tool.blue").tap()
        expect("Blue is in use") { thing("tool.blue").isSelected }
        let tool = thing("tool.blue").frame, arrow = thing("undo").frame, at = CGPoint(x: 78, y: tool.midY)
        // The tip only taps: that is for the tool, and leaves nothing on the paper.
        Fingers.move([[at]], seconds: 0.03, rest: 0.03)
        usleep(300_000)
        XCTAssertEqual(lines, 0, "A tap on a tool has left a mark")
        XCTAssertTrue(thing("tool.blue").isSelected)
        // It moves on: that is writing.
        Fingers.move([[at, CGPoint(x: 100, y: at.y + 24), CGPoint(x: 84, y: at.y + 60)]], seconds: 0.25, rest: 0.02)
        expect("The line is on the page") { lines == 1 }
        XCTAssertTrue(thing("tool.blue").isSelected, "Writing over the tools has picked another one")
        keep("tools out of the way")
        // Written on right away, where the red pencil and the arrows were.
        Fingers.move([[CGPoint(x: 80, y: thing("tool.red").frame.midY), CGPoint(x: 110, y: at.y + 130)]], seconds: 0.2, rest: 0.02)
        Fingers.move([[CGPoint(x: 72, y: at.y + 210), CGPoint(x: 110, y: at.y + 214)]], seconds: 0.2, rest: 0.02)
        expect("Three lines") { lines == 3 }
        sleep(2)
        XCTAssertEqual(thing("tool.blue").frame, tool, "The tools are not where they were")
        XCTAssertEqual(thing("undo").frame, arrow, "The arrows are not where they were")
        keep("tools back again")
        XCTAssertTrue(thing("tool.red").isHittable, "The tools did not come back")
        thing("tool.red").tap()
        expect("And they work") { thing("tool.red").isSelected }
        thing("undo").tap()
        expect("The arrows too") { lines == 2 }
    }

    func testLyingDown() {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        expect("Lying") { app.frame.width > app.frame.height }
        usleep(700_000)
        expect("The line is there") { lines == 1 }
        write(.init(dx: 0.3, dy: 0.5), .init(dx: 0.7, dy: 0.5))
        expect("One more") { lines == 2 }
        keep("lying")
        next()
        expect("Turned lying down") { page.label == "Page 2 of 2" }
        XCUIDevice.shared.orientation = .portrait
        usleep(700_000)
        back()
        expect("Both lines") { page.label.hasPrefix("Page 1") && lines == 2 }
        keep("upright")
    }
}
