import XCTest

/// Email import as a release build offers it (`--release-flags`: the release build's switches in a
/// debug build): Gmail first, by app password, never a Google sign-in; then Outlook and Hotmail with
/// Microsoft's own sign-in; then iCloud, Yahoo and AOL. Nothing here connects to a server: Microsoft's
/// page is played by `--demo-signin` (closed, or left without access).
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

    private func launchTheInboxes(_ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--release-flags", "--demo-inbox", "--reset-inbox", "--empty-demo-data",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + more
        app.launch()
        return app
    }

    func testGmailInAReleaseBuildIsReachedByAnAppPassword() {
        let app = launchTheInboxes()

        let gmail = app.buttons["connect-gmail-imap"]
        XCTAssertTrue(gmail.waitForExistence(timeout: 20), "Gmail is offered")
        for id in ["connect-icloud", "connect-yahoo", "connect-aol", "connect-other"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) is offered")
        }
        XCTAssertFalse(app.buttons["connectGmail"].exists, "no Google sign-in in a release build")
        // Gmail first, then Outlook and Hotmail with Microsoft's sign-in, then iCloud.
        let outlook = app.buttons["connectMicrosoft"]
        XCTAssertTrue(outlook.exists, "Outlook and Hotmail are offered")
        XCTAssertTrue(outlook.label.contains("Sign in with Microsoft. A work or school account may need its organization's approval."), outlook.label)
        XCTAssertLessThan(gmail.frame.minY, outlook.frame.minY)
        XCTAssertLessThan(outlook.frame.minY, app.buttons["connect-icloud"].frame.minY)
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

    /// Microsoft takes no password from other apps for Outlook, Hotmail, Live or MSN mail: such an address
    /// typed for "Other email" is led to Microsoft's sign-in as it is typed, before any password is asked
    /// for. Someone else's domain is asked for its password as before. A sign-in left without access says
    /// so, offers the other ways in, and connects nothing.
    func testAnOutlookAddressGoesToMicrosoftsSignIn() {
        let app = launchTheInboxes(["--demo-signin=refused"])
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
        XCTAssertTrue(note.waitForExistence(timeout: 5), "a Hotmail address is led to Microsoft as it is typed")
        XCTAssertTrue(app.staticTexts["Enter your email address, then sign in with Microsoft."].exists, "the page's own line changes with it")
        XCTAssertFalse(app.staticTexts["Enter your email address, an app password and your provider's IMAP server."].exists,
                       "no app password or server is asked for")
        XCTAssertFalse(password.exists, "no password is asked for")
        XCTAssertFalse(app.buttons["imapConnect"].exists)
        XCTAssertFalse(app.textFields["imapHost"].exists)
        let why = "Microsoft doesn't take passwords from other apps for Outlook, Hotmail, Live or MSN mail, so this inbox connects with Microsoft's own sign-in."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", why)).firstMatch.exists, "one plain line says why")
        let grants = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Microsoft's sign-in lets Pausely read your mail and see your address, nothing else")).firstMatch
        XCTAssertTrue(grants.exists, "and what the sign-in grants")
        XCTAssertFalse(app.staticTexts["A work or school account may need its organization's approval first."].exists, "a Hotmail address is personal")

        // Microsoft's page, left without access: said here, with the other ways in; nothing connected.
        let signIn = app.buttons["microsoftSignInButton"]
        let problem = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@",
                                                           "Microsoft didn't give Pausely access to this mailbox, so nothing was connected.")).firstMatch
        XCTAssertTrue(signIn.tap(until: problem.exists, within: 8), "the sign-in comes back without access, and says so")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "nothing covers what it says")
        XCTAssertTrue(app.buttons["microsoftByHandButton"].exists, "adding by hand is offered")
        let screenshots = app.buttons["microsoftScreenshotsButton"]
        XCTAssertTrue(screenshots.tap(until: app.buttons["chooseScreenshotsButton"].exists, within: 8), "and importing from screenshots opens")
        XCTAssertTrue(app.buttons["screenshotImportClose"].tap(until: !app.buttons["chooseScreenshotsButton"].exists, within: 8))
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "and closes back to the page")
        XCTAssertFalse(password.exists, "still no password")

        // Back on the list: nothing was connected.
        XCTAssertTrue(app.buttons["Cancel"].tap(until: !address.exists, within: 8))
        XCTAssertTrue(other.waitForExistence(timeout: 5), "the inboxes to choose from, as before")
        XCTAssertFalse(app.staticTexts["Your inboxes"].exists, "no inbox connected")
        XCTAssertFalse(element(app, "inboxProblem").exists, "said once, where the person was: not again on the list")
    }

    /// Outlook from the list: a sign-in closed on Microsoft's page is a quiet stop; one left without
    /// access says so, with the other ways in. Neither connects anything.
    func testOutlookFromTheListConnectsNothingWithoutAccess() {
        var app = launchTheInboxes(["--demo-signin=cancel"])
        var outlook = app.buttons["connectMicrosoft"]
        XCTAssertTrue(outlook.waitForExistence(timeout: 20))
        outlook.tap()
        let problem = element(app, "inboxProblem")
        XCTAssertFalse(problem.waitForExistence(timeout: 3), "closing Microsoft's page is not a problem")
        XCTAssertTrue(outlook.waitForExistence(timeout: 5), "the inboxes to choose from, as before")
        XCTAssertFalse(app.staticTexts["Your inboxes"].exists, "no inbox connected")

        app.terminate()
        app = launchTheInboxes(["--demo-signin=refused"])
        outlook = app.buttons["connectMicrosoft"]
        XCTAssertTrue(outlook.waitForExistence(timeout: 20))
        let refused = element(app, "inboxProblem")
        XCTAssertTrue(outlook.tap(until: refused.exists, within: 8), "left without access: said")
        XCTAssertEqual(refused.label, "Microsoft didn't give Pausely access to this mailbox, so nothing was connected. A work or school account may need its organization's approval first: its IT administrator can give it. Until then, you can import from screenshots or add subscriptions by hand.")
        // On screen on the way back, above the inboxes, without scrolling (it was two screens below, 2026-11-30).
        let screen = app.windows.firstMatch.frame
        let inView = expectation(for: NSPredicate { _, _ in screen.contains(refused.frame) }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [inView], timeout: 5), .completed, "on screen: \(refused.frame) in \(screen)")
        XCTAssertLessThan(refused.frame.minY, outlook.frame.minY, "above the inboxes")
        XCTAssertTrue(app.buttons["notApprovedScreenshotsButton"].exists)
        XCTAssertTrue(app.buttons["notApprovedByHandButton"].exists)
        XCTAssertFalse(app.staticTexts["Your inboxes"].exists, "no inbox connected")
    }
}
