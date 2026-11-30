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

    /// Types until the field holds `expected`. Under load the simulator can drop a key, so what was
    /// typed is then deleted and the whole of `expected` typed again (three tries at most).
    private func type(_ keys: String, into field: XCUIElement, until expected: String) {
        var keys = keys
        for _ in 0..<3 {
            field.typeText(keys)
            let typed = field.value as? String ?? ""
            if typed == expected { return }
            keys = String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count + 2) + expected
        }
        XCTAssertEqual(field.value as? String, expected)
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

    /// Microsoft takes no password from other apps for Outlook, Hotmail, Live or MSN mail, and its own
    /// sign-in is not in a release build: such an address is answered as it is typed, before any password
    /// is asked for, with the other ways in. Someone else's domain is asked for its password as before.
    func testAnOutlookAddressIsAnsweredBeforeAnyPassword() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--release-flags", "--demo-inbox", "--reset-inbox", "--empty-demo-data",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let other = app.buttons["connect-other"]
        XCTAssertTrue(other.waitForExistence(timeout: 20))
        for _ in 0..<3 where other.frame.maxY > app.windows.firstMatch.frame.maxY - 80 { app.swipeUp() }
        let address = app.textFields["imapAddress"]
        XCTAssertTrue(other.tap(until: address.exists, within: 8), "Other email opens the page for any server")

        let note = element(app, "microsoftNote")
        let password = app.secureTextFields["imapPassword"]
        // Someone's own domain is not Microsoft's: its password is asked for.
        address.tap()
        type("Jane.Doe@example.org", into: address, until: "Jane.Doe@example.org")
        XCTAssertTrue(password.exists, "jane@example.org is asked for its password")
        XCTAssertFalse(note.exists)

        type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "example.org".count) + "Hotmail.co.uk",
             into: address, until: "Jane.Doe@Hotmail.co.uk")
        XCTAssertTrue(note.waitForExistence(timeout: 5), "a Hotmail address is answered as it is typed")
        XCTAssertFalse(password.exists, "no password is asked for")
        XCTAssertFalse(app.buttons["imapConnect"].exists, "nothing to connect")
        XCTAssertFalse(app.textFields["imapHost"].exists)
        let yet = "Microsoft no longer lets other apps sign in to Outlook, Hotmail, Live or MSN mail with a password, so Pausely can't connect this inbox yet."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", yet)).firstMatch.exists, "said plainly, with no date")
        XCTAssertTrue(app.buttons["microsoftByHandButton"].exists, "adding by hand is offered")
        let screenshots = app.buttons["microsoftScreenshotsButton"]
        XCTAssertTrue(screenshots.tap(until: app.buttons["chooseScreenshotsButton"].exists, within: 8), "and importing from screenshots opens")
        XCTAssertTrue(app.buttons["screenshotImportClose"].tap(until: !app.buttons["chooseScreenshotsButton"].exists, within: 8))
        XCTAssertTrue(note.waitForExistence(timeout: 5), "and closes back to the answer")
    }
}
