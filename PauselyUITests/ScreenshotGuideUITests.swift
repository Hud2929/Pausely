import XCTest

/// The first run leads with a screenshot (2026-12-06): the tally's first and main button opens the guide to Apple's
/// list of subscriptions, its three steps, and the photo picker from step 3. Then the trip: step 1's link, away for a
/// moment, and back, where the picker opens by itself. Each state is kept as a screenshot attachment.
@MainActor
final class ScreenshotGuideUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func keep(_ name: String, _ screenshot: XCUIScreenshot) {
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func wait(until condition: @autoclosure () -> Bool, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(250_000)
        }
        return condition()
    }

    /// The system's photo picker, in front of the guide: its own Cancel, or the guide's buttons out of reach under it.
    private func pickerIsShowing(_ app: XCUIApplication) -> Bool {
        app.buttons["Cancel"].exists || app.navigationBars["Photos"].exists || app.navigationBars["Screenshots"].exists
    }

    private func closePicker(_ app: XCUIApplication, guide: XCUIElement) -> Bool {
        let cancel = app.buttons["Cancel"]
        if cancel.exists { cancel.tap() } else { app.swipeDown(velocity: .fast) }
        return wait(until: guide.isHittable, timeout: 6)
    }

    func testTheTallyLeadsWithAScreenshotAndItsGuide() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-state", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let guess = app.buttons["getStartedButton"]
        XCTAssertTrue(wait(until: guess.isHittable, timeout: 10), "the first screen asks for a guess")
        let screenshot = app.buttons["firstRunScreenshotImportButton"]
        XCTAssertTrue(guess.tap(until: screenshot.exists), "the tally opens")
        let spotify = app.buttons["Spotify"]
        XCTAssertTrue(spotify.waitForExistence(timeout: 5), "the services are still there to tap")
        XCTAssertLessThan(screenshot.frame.maxY, spotify.frame.minY, "the screenshot comes first, above the services")
        XCTAssertTrue(app.staticTexts["Or tap them"].exists, "the services have their own heading")
        XCTAssertTrue(app.buttons["noneOfTheseButton"].exists, "skip stays")
        keep("1 tally", app.screenshot())

        // The guide: three steps, the way there in words, and the other ways in.
        let openApple = app.buttons["openAppleSubscriptionsButton"]
        XCTAssertTrue(screenshot.tap(until: openApple.exists, within: 8), "the guide opens")
        for title in ["Step 1: Open your Apple subscriptions", "Step 2: Take a screenshot", "Step 3: Come back and choose it"] {
            XCTAssertTrue(app.staticTexts[title].exists, "\(title) is shown")
        }
        XCTAssertTrue(app.staticTexts["Or open Settings, tap your name, then Subscriptions."].exists)
        XCTAssertTrue(app.staticTexts["Press the side button and the volume up button at the same time."].exists,
                      "this simulator has no Home button")
        let choose = app.buttons["chooseScreenshotsButton"]
        XCTAssertTrue(choose.exists)
        keep("2 guide", app.screenshot())

        // Step 3 opens the photo picker.
        XCTAssertTrue(choose.tap(until: pickerIsShowing(app), within: 8), "step 3 opens the photo picker")
        keep("3 picker from step 3", XCUIScreen.main.screenshot())
        XCTAssertTrue(closePicker(app, guide: openApple), "the picker closes back onto the guide")

        // Step 1: the documented link leaves the app (on this simulator, which has no App Store, for Safari and Apple's
        // account page); back after a moment, the picker opens by itself. XCUITest here does not see Safari's state (it
        // reported Pausely in front while the capture showed Safari), so the departure is proven by what follows: the
        // picker opens by itself only after the app was in the background for `ScreenshotGuideTrip.minimumAway`.
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        func elsewhere() -> Bool { safari.state == .runningForeground || app.state != .runningForeground }
        openApple.tap()
        _ = wait(until: elsewhere(), timeout: 12)
        usleep(3_000_000)
        keep("4 where the link went", XCUIScreen.main.screenshot())
        app.activate()
        XCTAssertTrue(wait(until: pickerIsShowing(app), timeout: 15), "back from the trip, the picker opens by itself")
        keep("5 back: picker opened by itself", XCUIScreen.main.screenshot())
        XCTAssertTrue(closePicker(app, guide: openApple))
        keep("6 guide after returning", app.screenshot())

        // Once only: another trip does not open it again.
        openApple.tap()
        _ = wait(until: elsewhere(), timeout: 12)
        usleep(3_000_000)
        app.activate()
        XCTAssertTrue(wait(until: openApple.isHittable, timeout: 10))
        usleep(2_000_000)
        XCTAssertFalse(pickerIsShowing(app), "the picker opens by itself only once")
        XCTAssertTrue(choose.exists)
    }

    /// Apple's list read into the review, as the parser reads it: without prices (usual prices where the price book has
    /// one; the rest wait, with "Add price") and with prices. The expired row is listed, never ticked.
    func testApplesListReadsIntoTheReview() {
        for (state, name) in [("apple", "7 review: Apple list without prices"), ("apple-priced", "8 review: Apple list with prices")] {
            let app = XCUIApplication()
            app.launchArguments = ["--uitesting", "--demo-mode", "--empty-demo-data", "--demo-screenshot-import=\(state)",
                                   "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            let confirm = app.buttons["confirmScreenshotImportButton"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 10), "\(state): the review")
            XCTAssertTrue(app.descendants(matching: .any)["screenshotRow_Apple Music"].exists, "\(state): Apple Music is read")
            XCTAssertTrue(app.staticTexts["Expired or cancelled"].exists, "\(state): Max is listed as expired")
            if state == "apple" {
                XCTAssertTrue(app.descendants(matching: .any)["screenshotRow_iCloud+"].label.contains("No price found"),
                              "\(state): iCloud+ waits for its price")
                XCTAssertEqual(confirm.label, "Add 2 to my list", "\(state): Apple Music and Disney+ at their usual prices")
            } else {
                XCTAssertEqual(confirm.label, "Add 3 to my list", "\(state): every active row, at its own price")
            }
            keep(name, app.screenshot())
            if state == "apple" {
                // The row without a price opens its editor at the price, with the plans to tap.
                let cloud = app.descendants(matching: .any)["screenshotRow_iCloud+"]
                let plan = app.buttons["planChoice_1"]
                XCTAssertTrue(cloud.tap(until: plan.exists, within: 6), "the editor offers iCloud+'s plans")
                keep("9 editor: plans for a row without a price", app.screenshot())
            }
            app.terminate()
        }
    }
}
