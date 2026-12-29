import XCTest

final class ShelfFlows: Flow {
    private func menu(_ names: String...) {
        thing("More").tap()
        for n in names {
            let b = app.buttons[n].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 4), "\(n) is not in the menu")
            b.tap()
        }
    }

    func testPapersAndLines() {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        for p in ["Yellow", "Green", "Night"] {
            menu("Paper", p)
            usleep(500_000)
            XCTAssertEqual(lines, 1)
            keep("paper \(p)")
        }
        menu("Lines", "College")
        usleep(400_000)
        keep("college")
        menu("Lines", "None")
        usleep(400_000)
        keep("plain")
        app.terminate()
        start()
        expect("The page is kept") { lines == 1 }
        keep("kept paper")
    }

    func testAllPages() {
        for i in 0 ..< 4 {
            for k in 0 ... i { write(.init(dx: 0.3, dy: 0.2 + 0.06 * Double(k)), .init(dx: 0.7, dy: 0.2 + 0.06 * Double(k))) }
            if i < 3 { next(); expect("Page \(i + 2)") { page.label.hasPrefix("Page \(i + 2) ") } }
        }
        thing("All pages").tap()
        XCTAssertTrue(thing("page.2").waitForExistence(timeout: 5))
        usleep(900_000)
        keep("all pages")
        thing("page.2").tap()
        expect("The second page") { page.exists && page.label == "Page 2 of 4" && lines == 2 }
        // Torn out and put back.
        menu("Tear out this page")
        expect("One page less") { page.label == "Page 2 of 3" && lines == 3 }
        keep("torn out")
        thing("notice.button").tap()
        expect("It is back") { page.label == "Page 2 of 4" && lines == 2 }
    }

    func testNotebooks() {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        thing("Notebooks").tap()
        XCTAssertTrue(thing("new").waitForExistence(timeout: 5))
        usleep(700_000)
        keep("shelf")
        thing("new").tap()
        expect("A new notebook") { page.exists && page.label == "Page 1 of 1" && lines == 0 }
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        write(.init(dx: 0.3, dy: 0.4), .init(dx: 0.7, dy: 0.4))
        thing("Notebooks").tap()
        XCTAssertTrue(thing("new").waitForExistence(timeout: 5))
        usleep(700_000)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "cover").count, 2)
        // A name on the label, written.
        app.descendants(matching: .any).matching(identifier: "label").element(boundBy: 0).tap()
        let label = thing("label.paper")
        XCTAssertTrue(label.waitForExistence(timeout: 4))
        usleep(700_000)
        label.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.35)).press(forDuration: 0.02, thenDragTo: label.coordinate(withNormalizedOffset: .init(dx: 0.7, dy: 0.3)))
        label.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.6)).press(forDuration: 0.02, thenDragTo: label.coordinate(withNormalizedOffset: .init(dx: 0.6, dy: 0.6)))
        keep("label")
        app.buttons["Done"].tap()
        usleep(1_200_000)
        keep("shelf with a label")
        app.descendants(matching: .any).matching(identifier: "cover").element(boundBy: 0).tap()
        expect("The notebook used last comes first") { page.exists && lines == 2 }
        // Thrown away and put back.
        thing("Notebooks").tap()
        XCTAssertTrue(thing("new").waitForExistence(timeout: 5))
        usleep(700_000)
        app.descendants(matching: .any).matching(identifier: "cover").element(boundBy: 0).press(forDuration: 1.1)
        XCTAssertTrue(app.buttons["Throw away"].waitForExistence(timeout: 4))
        keep("cover menu")
        app.buttons["Throw away"].tap()
        expect("Gone") { app.descendants(matching: .any).matching(identifier: "cover").count == 1 }
        thing("notice.button").tap()
        expect("Back") { app.descendants(matching: .any).matching(identifier: "cover").count == 2 }
    }

    func testSharing() {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        menu("Share this page")
        XCTAssertTrue(app.descendants(matching: .any)["ActivityListView"].firstMatch.waitForExistence(timeout: 20) || app.popovers.firstMatch.exists, "Nothing to share with")
        usleep(800_000)
        keep("share")
    }

    func testEverythingHasAName() throws {
        write(.init(dx: 0.3, dy: 0.3), .init(dx: 0.7, dy: 0.3))
        let kinds: XCUIAccessibilityAuditType = .all
        var found = 0
        func audit(_ place: String) throws {
            try app.performAccessibilityAudit(for: kinds) { issue in
                // The words grow with the text size of the iPad only as far as there is room for them: that is meant.
                if issue.compactDescription.contains("partially") { return true }
                found += 1
                print("AUDIT \(place): \(issue.auditType.rawValue) \(issue.compactDescription) | \(issue.element?.identifier ?? "-") \(issue.element?.label ?? "-") \(issue.element?.frame ?? .zero)")
                return true
            }
        }
        try audit("page")
        thing("Notebooks").tap()
        XCTAssertTrue(thing("new").waitForExistence(timeout: 5))
        usleep(700_000)
        try audit("shelf")
        keep("audited shelf")
        thing("cover").tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        usleep(700_000)
        thing("All pages").tap()
        XCTAssertTrue(thing("page.1").waitForExistence(timeout: 5))
        usleep(700_000)
        try audit("pages")
        keep("audited pages")
        XCTAssertEqual(found, 0, "The accessibility audit found something, see AUDIT in the log")
    }
}
