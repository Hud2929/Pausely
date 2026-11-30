import XCTest

/// "Decide later" on a verdict asks when to ask again, and says when it will. Netflix on the demo list
/// renews in five days, so "Tomorrow" and "The day before it renews" are both before it. A demo launch
/// answers the notification prompt itself (`--demo-reminders`), as `FirstRunPlanTests` describes.
@MainActor
final class DecideLaterUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-verdict=Netflix",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-selected_currency", "USD"] + flags
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Tomorrow as the confirmation writes it ("Mon, Nov 30").
    private var tomorrow: String {
        let day = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        return day.formatted(Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }

    func testDecideLaterAsksWhenAndSaysWhenItWillAsk() {
        let app = launch(["--demo-reminders=ask"])
        let later = app.buttons["verdictLaterButton"]
        XCTAssertTrue(later.waitForExistence(timeout: 15), "the verdict opens")
        let choice = app.buttons["decideLater_tomorrow"]
        XCTAssertTrue(later.tap(until: choice.exists), "Decide later offers times to be asked")
        XCTAssertTrue(app.buttons["decideLater_dayBeforeRenewal"].exists, "a renewal five days away has a day before it")
        XCTAssertTrue(element(app, "decideLaterCloseButton").exists, "and a plain close")
        XCTAssertFalse(app.buttons["verdictKeepButton"].exists, "the times take the answers' place")

        let confirmation = element(app, "decideLaterConfirmation")
        XCTAssertTrue(choice.tap(until: confirmation.exists, within: 8), "choosing a time (and allowing notifications) confirms it")
        XCTAssertEqual(confirmation.label.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " "),
                       "Pausely will ask you again on \(tomorrow) at 10:00 AM.")
        XCTAssertTrue(app.buttons["decideLaterDoneButton"].exists)
    }

    /// Refused earlier: nothing is promised that cannot happen, so no times are offered.
    func testWithNotificationsRefusedNoTimesAreOffered() {
        let app = launch(["--demo-reminders=denied"])
        let later = app.buttons["verdictLaterButton"]
        XCTAssertTrue(later.waitForExistence(timeout: 15))
        later.tap()
        sleep(2)
        XCTAssertFalse(app.buttons["decideLater_tomorrow"].exists)
        XCTAssertFalse(element(app, "decideLaterConfirmation").exists)
    }

    /// Put off before, and renewed twice since: the slip says what waiting has cost (2 × $15.99).
    func testAVerdictPutOffBeforeSaysWhatWaitingCost() {
        let app = launch(["--demo-decide-later"])
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "You first put this off on")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 15), "the line about waiting is on the slip")
        XCTAssertTrue(line.label.hasSuffix("It has charged $31.98 since."), line.label)
    }
}
