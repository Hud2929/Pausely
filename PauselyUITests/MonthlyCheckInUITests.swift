import XCTest

/// The monthly check-in, opened from its row on Home. `--demo-checkin=home` puts in months of history
/// for the demo list and treats today as the first week of a month, when Home offers the check-in.
@MainActor
final class MonthlyCheckInUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// This month's name as the check-in writes it in English ("November").
    private var month: String {
        Date().formatted(Date.FormatStyle().month(.wide).locale(Locale(identifier: "en_US")))
    }

    func testTheCheckInOpensFromHomeAndHomeLetsGoOnceItIsRead() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-tab=0", "--demo-checkin=home",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-selected_currency", "USD"]
        app.launch()

        let row = element(app, "checkInRow")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "Home offers the check-in")
        XCTAssertTrue(row.label.hasPrefix("Your \(month) check-in"), row.label)

        let review = app.buttons["checkInReviewButton"]
        XCTAssertTrue(row.tap(until: review.exists, within: 8), "the row opens the check-in")
        XCTAssertTrue(app.staticTexts["\(month) check-in"].exists, "headed with its month")
        let paid = element(app, "checkInPaid")
        XCTAssertTrue(paid.exists && paid.label.hasPrefix("Paid in \(month)"), "the slip says what was paid: \(paid.label)")
        XCTAssertTrue(review.label.hasPrefix("Review what renews in "), review.label)

        // The first renewal still waiting for a decision opens from it, over the check-in.
        let keep = app.buttons["verdictKeepButton"]
        XCTAssertTrue(review.tap(until: keep.exists, within: 8), "Review opens that renewal's verdict")
        XCTAssertTrue(app.buttons["verdictCloseButton"].tap(until: !keep.exists, within: 8))

        // Read once, Home no longer points at it.
        let close = app.buttons["checkInCloseButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(close.tap(until: !review.exists, within: 8), "Close leaves the check-in")
        XCTAssertTrue(app.tab("tabHome").waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(element(app, "checkInRow").exists, "an opened check-in leaves Home")
    }
}
