import XCTest

/// The quick tour (the owner, 2026-12-08: "a little quick tutorial on the app for all new users"): five pages
/// that turn forward and back, "Skip" on every page but the last, "Get started" on the last, and the same tour
/// from Profile at any time.
final class QuickTourUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private let titles = ["See it all on Home", "Add with a screenshot", "A reminder before each charge",
                          "See where it goes", "Make it yours"]
    private let steps = ["Step 1: Home", "Step 2: Home", "Step 3: Subscriptions",
                         "Step 4: Insights", "Step 5: Profile"]

    func testTheTourTurnsForwardAndBackAndEndsOnGetStarted() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-quick-tour", "-AppleLanguages", "(en)"]
        app.launch()

        let title = app.staticTexts["quickTourTitle"]
        let step = app.staticTexts["quickTourStep"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "the tour did not open")
        XCTAssertEqual(title.label, titles[0])
        XCTAssertEqual(step.label, steps[0])
        XCTAssertTrue(app.buttons["quickTourSkip"].exists, "the first page can be skipped")
        XCTAssertFalse(app.buttons["quickTourBack"].exists, "the first page has nothing to go back to")

        let next = app.buttons["quickTourNext"]
        for index in 1..<titles.count {
            XCTAssertTrue(next.tap(until: title.label == titles[index], within: 5), "Continue did not turn to \"\(titles[index])\"")
            XCTAssertEqual(step.label, steps[index], "walkthrough did not advance to \(steps[index])")
        }
        XCTAssertTrue(app.buttons["quickTourDone"].exists, "the last page ends on Get started")
        XCTAssertEqual(app.buttons["quickTourDone"].label, "Get started")
        XCTAssertFalse(app.buttons["quickTourSkip"].exists, "nothing left to skip on the last page")

        let back = app.buttons["quickTourBack"]
        XCTAssertTrue(back.tap(until: title.label == titles[3], within: 5), "the back arrow did not go back a page")
        XCTAssertEqual(step.label, steps[3])
        XCTAssertTrue(app.buttons["quickTourNext"].exists)

        // Advancing to the final step and tapping Get started closes the walkthrough cleanly onto Home.
        XCTAssertTrue(next.tap(until: app.buttons["quickTourDone"].exists, within: 5))
        XCTAssertTrue(app.buttons["quickTourDone"].tap(until: !title.exists, within: 10), "Get started did not close the walkthrough")
        XCTAssertTrue(app.staticTexts["spendTotal"].waitForExistence(timeout: 5), "finishing the walkthrough leaves the person on Home")
    }

    func testProfileOpensTheTourAndSkipClosesIt() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "-AppleLanguages", "(en)"]
        app.launch()

        XCTAssertTrue(app.tab("tabProfile").waitForExistence(timeout: 20))
        let row = app.buttons["quickTourButton"]
        XCTAssertTrue(app.tab("tabProfile").tap(until: row.exists, within: 10), "Profile has no Quick tour row")
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable, "the Quick tour row can be reached by scrolling")

        let title = app.staticTexts["quickTourTitle"]
        XCTAssertTrue(row.tap(until: title.exists, within: 10), "the row did not open the tour")
        XCTAssertEqual(title.label, titles[0])
        XCTAssertTrue(app.buttons["quickTourSkip"].tap(until: !title.exists, within: 10), "Skip did not close the tour")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "closing the tour leaves Profile where it was")
    }
}
