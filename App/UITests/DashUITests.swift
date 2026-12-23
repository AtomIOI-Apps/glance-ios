import XCTest

/// Runs on made-up data (`-demo`), so it needs no server. Screenshots are kept for review without a Mac.
final class DashUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ extra: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + extra
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func closeSheet(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
    }

    func testTour() {
        let app = launch()
        XCTAssertTrue(any(app, "attention-down-Cloud").waitForExistence(timeout: 20), "down service is listed first")
        XCTAssertTrue(any(app, "freshness").label.contains("Updated"), "home says how fresh it is")
        snap("01-home")
        app.swipeUp()
        snap("02-home-tasks")
        app.swipeUp()
        snap("03-home-feeds")

        for (n, tab) in ["Media", "Lab", "Agents", "Health"].enumerated() {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 10), "\(tab) opens")
            snap("1\(n)-\(tab.lowercased())")
            app.swipeUp()
            snap("1\(n)-\(tab.lowercased())-lower")
        }
    }

    func testHomeRowsOpenTheRightPlace() {
        let app = launch()
        let blocked = any(app, "attention-blocked")
        XCTAssertTrue(blocked.waitForExistence(timeout: 20), "waiting row exists")
        blocked.tap()
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "backup schedule")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "blocked column is showing")
        snap("20-blocked")
        card.tap()
        XCTAssertTrue(app.staticTexts["Pick nightly or weekly."].waitForExistence(timeout: 5), "card sheet shows the note")
        snap("21-card")
        closeSheet(app)

        app.tabBars.buttons["Home"].tap()
        let heart = any(app, "attention-health-rhr")
        XCTAssertTrue(heart.waitForExistence(timeout: 5), "health row exists")
        heart.tap()
        XCTAssertTrue(app.navigationBars["Health"].waitForExistence(timeout: 5), "health row opens Health")
    }

    func testUsageRefresh() {
        let app = launch("-tab", "agents")
        let button = any(app, "usage-refresh")
        XCTAssertTrue(button.waitForExistence(timeout: 20), "refresh button exists")
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        app.buttons["Claude"].firstMatch.tap()
        let line = any(app, "usage-freshness")
        XCTAssertEqual(line.label, "Claude checked 21m ago", "says how old the numbers really are")
        snap("22-usage")
        button.tap()
        let fresh = expectation(for: NSPredicate(format: "label CONTAINS 'just now'"), evaluatedWith: line)
        wait(for: [fresh], timeout: 10)
        snap("23-usage-refreshed")
    }

    func testMetricGraph() {
        let app = launch("-tab", "health")
        let tile = any(app, "metric-hrv")
        XCTAssertTrue(tile.waitForExistence(timeout: 20), "HRV tile exists")
        tile.tap()
        let value = app.staticTexts["metric-value"]
        XCTAssertTrue(value.waitForExistence(timeout: 5), "sheet opens")
        let before = value.label
        snap("30-metric")
        let graph = any(app, "metric-graph")
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: graph.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        XCTAssertTrue(value.exists, "dragging the graph keeps the sheet open")
        XCTAssertEqual(value.label, before, "the newest value comes back when the finger lifts")
    }

    func testGuestSheet() {
        let app = launch("-tab", "lab")
        let guest = any(app, "guest-101")
        XCTAssertTrue(guest.waitForExistence(timeout: 20), "guest row exists")
        for _ in 0..<4 where !guest.isHittable { app.swipeUp() }
        guest.tap()
        XCTAssertTrue(app.staticTexts["Network"].waitForExistence(timeout: 5), "guest sheet opens")
        snap("31-guest")
    }

    func testSignInRefusesPlainHTTPOnTheInternet() {
        let app = launch("-signedOut")
        let address = app.textFields["address"]
        XCTAssertTrue(address.waitForExistence(timeout: 20), "sign-in shows when not paired")
        snap("40-sign-in")
        address.tap()
        address.typeText("http://example.com")
        app.textFields["code"].tap()
        app.textFields["code"].typeText("123456")
        app.buttons["Connect"].tap()
        XCTAssertTrue(any(app, "problem").waitForExistence(timeout: 5), "bad address is explained")
        snap("41-sign-in-problem")
    }
}
