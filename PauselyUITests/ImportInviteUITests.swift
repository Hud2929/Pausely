import XCTest

/// "Bring in the rest of your subscriptions": the page after the setup questions. Each of its two ways
/// opens its own screen and comes back to it, and it follows the questions once.
@MainActor
final class ImportInviteUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func launch(_ flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + flags
        app.launch()
        return app
    }

    func testBothWaysOpenFromThePageAndComeBackToIt() {
        let app = launch(["--demo-import-invite"])
        let title = element(app, "importInviteTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 20), "the page opens")
        XCTAssertTrue(app.buttons["importInviteNotNow"].exists, "nothing added yet: \"Not now\"")
        XCTAssertFalse(app.buttons["importInviteContinue"].exists)

        // From a screenshot: the importer opens, and closing it comes back here.
        let screenshots = app.buttons["importChoiceScreenshots"]
        let choose = app.buttons["chooseScreenshotsButton"]
        XCTAssertTrue(screenshots.tap(until: choose.exists, within: 8), "Import from screenshots opens the importer")
        XCTAssertTrue(app.buttons["screenshotImportClose"].tap(until: !choose.exists, within: 8), "the importer closes")
        XCTAssertTrue(title.waitForExistence(timeout: 5), "and the page is still there")

        // From email: the inboxes open, and closing comes back here.
        let email = app.buttons["importChoiceEmail"]
        let inboxes = NSPredicate { _, _ in
            app.buttons["connect-other"].exists || app.buttons["scanInboxesButton"].exists
        }
        email.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: inboxes, evaluatedWith: nil)], timeout: 10), .completed,
                       "Import from email opens the inboxes")
        XCTAssertTrue(app.buttons["Close"].tap(until: title.exists && title.isHittable, within: 8), "the inboxes close back to the page")
    }

    /// Three were imported while it was open: the page says so, and "Continue" goes on.
    func testWhatWasAddedIsCounted() {
        let app = launch(["--demo-import-invite=added"])
        let count = element(app, "importInviteAdded")
        XCTAssertTrue(count.waitForExistence(timeout: 20))
        XCTAssertEqual(count.label, "3 added to your list")
        XCTAssertTrue(app.buttons["importInviteContinue"].exists)
        XCTAssertFalse(app.buttons["importInviteNotNow"].exists, "once something is added, it is Continue")
    }

    /// After the setup questions, once: the next time the questions are answered, it is not offered again.
    func testThePageFollowsTheSetupQuestionsOnce() {
        func answerTheQuestions(_ app: XCUIApplication) {
            let goal = element(app, "planGoal_cutUnused")
            XCTAssertTrue(goal.waitForExistence(timeout: 20), "the setup questions open")
            let settled = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: goal)
            XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
            XCTAssertTrue(goal.tap(until: self.element(app, "planLead_3").exists, within: 8))
            XCTAssertTrue(element(app, "planLead_3").tap(until: self.element(app, "planMilestonesOn").exists, within: 8))
            element(app, "planMilestonesOn").tap()
        }
        var app = launch(["--demo-first-run-plan", "--demo-reminders=on", "--reset-state"])
        answerTheQuestions(app)
        let title = element(app, "importInviteTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "the page follows the questions")
        XCTAssertTrue(app.buttons["importInviteNotNow"].tap(until: !title.exists, within: 10), "Not now goes on")

        app.terminate()
        app = launch(["--demo-first-run-plan", "--demo-reminders=on"])
        answerTheQuestions(app)
        XCTAssertFalse(element(app, "importInviteTitle").waitForExistence(timeout: 5), "shown once")
    }
}
