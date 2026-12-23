import XCTest

/// The lock on opening Pausely, through the screens. `--demo-app-lock` stands in an iPhone with Face ID that
/// confirms its owner when "Unlock with Face ID" is tapped (no prompt comes up by itself in the demo).
@MainActor
final class AppLockUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-app-lock",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-selected_currency", "USD"] + extra
        app.launch()
        return app
    }

    func testTheListStaysCoveredUntilThePersonIsLetInAndAgainAfterTimeAway() {
        let app = launch(["--demo-tab=1"])
        let unlock = app.buttons["appLockUnlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 20), "opening asks first")
        XCTAssertEqual(unlock.label, "Unlock with Face ID")
        XCTAssertTrue(app.staticTexts["Pausely is locked"].exists)
        XCTAssertFalse(app.tab("tabHome").exists, "nothing of the app can be reached under the lock, not even by VoiceOver")

        XCTAssertTrue(unlock.tap(until: !unlock.exists, within: 8), "Face ID lets the person in")
        XCTAssertTrue(app.tab("tabHome").waitForExistence(timeout: 5))
        XCTAssertTrue(app.tab("tabHome").isHittable)

        // A short look elsewhere does not ask again.
        XCUIDevice.shared.press(.home)
        sleep(5)
        app.activate()
        XCTAssertTrue(app.tab("tabHome").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["appLockUnlock"].waitForExistence(timeout: 3), "back within 30 seconds: no lock")

        // More than 30 seconds away, it asks again. The time counts from when iOS puts the app in the background,
        // which a busy simulator has been seen to do 4.5 seconds after the press.
        XCUIDevice.shared.press(.home)
        sleep(45)
        app.activate()
        XCTAssertTrue(app.buttons["appLockUnlock"].waitForExistence(timeout: 10), "back after 30 seconds: locked")
    }

    func testTheSwitchInPrivacyAndSecurity() {
        let app = launch(["--demo-settings=privacy"])
        let unlock = app.buttons["appLockUnlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 20))
        XCTAssertTrue(unlock.tap(until: !unlock.exists, within: 8))

        let toggle = app.switches["appLockToggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Lock Pausely'")).firstMatch
        XCTAssertTrue(row.label.contains("Asks for Face ID when you open Pausely"), row.label)
        XCTAssertTrue(row.label.contains("Widgets, reminders, Spotlight and Shortcuts are not locked."), row.label)

        XCTAssertTrue(toggle.tap(until: (toggle.value as? String) == "0", within: 5), "turning it off")
        XCTAssertTrue(toggle.tap(until: (toggle.value as? String) == "1", within: 5), "turning it on, once confirmed")

        // "Show in Spotlight", just below: on unless turned off, and it says what it shows.
        let spotlight = app.switches["spotlightToggle"].firstMatch
        XCTAssertTrue(spotlight.waitForExistence(timeout: 5))
        XCTAssertEqual(spotlight.value as? String, "1")
        let spotlightRow = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Show in Spotlight'")).firstMatch
        XCTAssertTrue(spotlightRow.label.contains("Spotlight finds each subscription by name and shows its price."), spotlightRow.label)
        XCTAssertTrue(spotlight.tap(until: (spotlight.value as? String) == "0", within: 5), "turning it off")
        XCTAssertTrue(spotlight.tap(until: (spotlight.value as? String) == "1", within: 5), "and on again, as this simulator had it")
    }
}
