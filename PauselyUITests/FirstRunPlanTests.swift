import XCTest

/// The three setup questions after a first sign-up, opened over Home with `--demo-first-run-plan`.
/// Choosing how early to be reminded is when iOS is asked for notifications, if it never has been.
/// A demo launch answers the prompt itself (Allow, or Don't Allow with `--demo-permission-answer=deny`),
/// and Home's own row then shows what was answered: it asks while nothing is decided, says
/// "Reminders are off" after a refusal, and is gone once reminders are allowed.
@MainActor
final class FirstRunPlanTests: XCTestCase {

    private static let willAsk = "Pausely will then ask to send you notifications so it can remind you."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-first-run-plan",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + flags
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// The goal question, answered with the goal a new profile has, then the lead question.
    private func reachTheLeadQuestion(_ app: XCUIApplication) -> String {
        let goal = element(app, "planGoal_cutUnused")
        XCTAssertTrue(goal.waitForExistence(timeout: 15), "the setup questions open over Home")
        let settled = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: goal)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed, "the questions can be answered")
        XCTAssertTrue(goal.tap(until: self.element(app, "planLead_3").exists), "a goal leads to the lead question")
        let caption = element(app, "planQuestionCaption")
        XCTAssertTrue(caption.waitForExistence(timeout: 3))
        return caption.label
    }

    /// Back on Home, the reminder row's words (nil when there is no row).
    private func homeReminderRow(_ app: XCUIApplication, afterClosingWith close: XCUIElement) -> String? {
        let home = app.tab("tabHome")
        XCTAssertTrue(close.tap(until: !self.element(app, "planQuestionCaption").exists, within: 8), "Not now closes the questions")
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        let row = element(app, "turnOnRemindersButton")
        return row.waitForExistence(timeout: 3) ? row.label : nil
    }

    func testNeverAskedTheLeadStepSaysSoAndChoosingALeadAsks() {
        let app = launch(["--demo-reminders=ask"])
        let caption = reachTheLeadQuestion(app)
        XCTAssertEqual(caption, "Sets your default reminder window across all subscriptions. " + Self.willAsk)

        XCTAssertTrue(element(app, "planLead_3").tap(until: self.element(app, "planMilestonesOn").exists, within: 8),
                      "after the answer the questions go on")
        XCTAssertNil(homeReminderRow(app, afterClosingWith: element(app, "curateCloseButton")),
                     "allowed at the lead step, Home has nothing left to ask")
    }

    func testARefusalAtTheLeadStepStillGoesOn() {
        let app = launch(["--demo-reminders=ask", "--demo-permission-answer=deny"])
        XCTAssertTrue(reachTheLeadQuestion(app).hasSuffix(Self.willAsk))
        XCTAssertTrue(element(app, "planLead_3").tap(until: self.element(app, "planMilestonesOn").exists, within: 8),
                      "after a refusal the questions go on")
        let row = homeReminderRow(app, afterClosingWith: element(app, "curateCloseButton"))
        XCTAssertEqual(row?.hasPrefix("Reminders are off"), true, "Home says what was answered: \(row ?? "no row")")
    }

    func testNotNowAtTheLeadStepAsksNothing() {
        let app = launch(["--demo-reminders=ask"])
        _ = reachTheLeadQuestion(app)
        let row = homeReminderRow(app, afterClosingWith: element(app, "curateCloseButton"))
        XCTAssertEqual(row?.hasPrefix("Get a heads-up before you're charged"), true, "still never asked: \(row ?? "no row")")
    }

    func testRefusedEarlierTheStepIsAsItWas() {
        let app = launch(["--demo-reminders=denied"])
        XCTAssertEqual(reachTheLeadQuestion(app), "Sets your default reminder window across all subscriptions.")
        XCTAssertTrue(element(app, "planLead_3").tap(until: self.element(app, "planMilestonesOn").exists, within: 8))
        let row = homeReminderRow(app, afterClosingWith: element(app, "curateCloseButton"))
        XCTAssertEqual(row?.hasPrefix("Reminders are off"), true, "\(row ?? "no row")")
    }
}
