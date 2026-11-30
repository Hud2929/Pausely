import XCTest

/// Email import as a release build offers it (`--release-flags`: the release build's switches in a
/// debug build): every inbox by app password, Gmail first, and choosing Gmail opens the page for an
/// app password, never a Google sign-in. Nothing here connects to a server.
@MainActor
final class EmailImportReleaseTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testGmailInAReleaseBuildIsReachedByAnAppPassword() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--release-flags", "--demo-inbox", "--reset-inbox", "--empty-demo-data",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let gmail = app.buttons["connect-gmail-imap"]
        XCTAssertTrue(gmail.waitForExistence(timeout: 20), "Gmail is offered")
        for id in ["connect-icloud", "connect-yahoo", "connect-aol", "connect-other"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) is offered")
        }
        XCTAssertFalse(app.buttons["connectGmail"].exists, "no Google sign-in in a release build")
        XCTAssertFalse(app.buttons["connectMicrosoft"].exists, "no Microsoft sign-in in a release build")
        // Gmail is listed first, above iCloud.
        XCTAssertLessThan(gmail.frame.minY, app.buttons["connect-icloud"].frame.minY)
        XCTAssertTrue(gmail.label.hasPrefix("Gmail"), gmail.label)

        let address = app.textFields["imapAddress"]
        XCTAssertTrue(gmail.tap(until: address.exists, within: 8), "Gmail opens the page for an app password")
        XCTAssertTrue(app.staticTexts["Connect Gmail"].exists, "the page is Gmail's")
        let what = "An app password is a separate password you make in your account's security settings, just for Pausely. Your main password stays private."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", what)).firstMatch.exists, "the page says what an app password is")
        let steps = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "2-Step Verification")).firstMatch
        XCTAssertTrue(steps.exists, "Gmail needs 2-Step Verification on")
        XCTAssertTrue(app.buttons["imapOpenPasswordPage"].exists, "the provider's own page is a tap away")
        XCTAssertTrue(app.buttons["imapOpenPasswordPage"].label.contains("myaccount.google.com"), app.buttons["imapOpenPasswordPage"].label)
        XCTAssertFalse(app.buttons["imapConnect"].isEnabled, "nothing to connect with yet")
        XCTAssertFalse(app.textFields["imapHost"].exists, "Gmail's server is known")
        let promise = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Pausely only reads: it opens your mailbox read-only, on this iPhone")).firstMatch
        XCTAssertTrue(promise.exists, "the page says what Pausely does with the mailbox and the password")
        XCTAssertTrue(promise.label.contains("Nothing from your mailbox is sent to Pausely."))
        XCTAssertTrue(promise.label.contains("kept in this iPhone's Keychain"))
    }
}
