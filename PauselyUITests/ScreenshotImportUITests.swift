import XCTest

/// Verifies the on-device screenshot import flow on the live app: ready screen, review slip
/// selection toggling, and adding detected subscriptions into the store.
@MainActor
final class ScreenshotImportUITests: XCTestCase {

    func testReadyScreenShowsPickAndAppleSubscriptionsActions() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-screenshot-import=ready", "-AppleLanguages", "(en)"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Import from screenshots"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chooseScreenshotsButton"].exists)
        XCTAssertTrue(app.buttons["takePhotoButton"].exists)
        XCTAssertTrue(app.buttons["openAppleSubscriptionsButton"].exists)
    }

    func testReviewSlipTogglesSelectionAndAddsSubscriptionsToList() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--empty-demo-data", "--demo-screenshot-import=results",
                               "-AppleLanguages", "(en)", "-debug_free_pro", "NO", "-debug_premium_override", "NO"]
        app.launch()

        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertEqual(confirm.label, "Add 3 to my list")

        // Untick Paramount+ and confirm count updates to 2, then tick back to 3.
        let paramount = app.buttons["screenshotRow_Paramount+"]
        XCTAssertTrue(paramount.waitForExistence(timeout: 5))
        XCTAssertTrue(paramount.tap(until: confirm.label == "Add 2 to my list"))
        XCTAssertTrue(paramount.tap(until: confirm.label == "Add 3 to my list"))

        // Inactive Hulu is shown below the active slip, never counted in the active total.
        XCTAssertTrue(app.staticTexts["Expired or cancelled"].exists)

        // Commit the 3 active subscriptions and confirm the outcome screen appears.
        let done = app.buttons["screenshotDoneButton"]
        XCTAssertTrue(confirm.tap(until: done.exists))
        XCTAssertTrue(app.staticTexts["Added to your list"].exists)
    }

    /// A bank's feed as the parser reads it: the title counts the three rows that look like subscriptions and asks the
    /// person to choose, because the gym's name is not in the catalog and starts unticked (R20); the shop purchases and
    /// the bill wait unticked under "Other charges", and ticking one adds it too.
    func testABankScreenshotCountsOnlyLikelySubscriptionsAndOffersTheRest() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--empty-demo-data", "--demo-screenshot-import=bank",
                               "-AppleLanguages", "(en)", "-debug_free_pro", "NO", "-debug_premium_override", "NO"]
        app.launch()

        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Found 3. Select the ones that are yours."].exists, "not the seven rows")
        XCTAssertEqual(confirm.label, "Add 2 to my list")
        XCTAssertFalse(app.buttons["screenshotRow_Corner Gym"].isSelected, "a name the catalog does not know starts unticked")
        // The title follows the ticks: the gym ticked too, all three are counted as subscriptions; unticked, it asks again.
        tick("Corner Gym", in: app, until: app.staticTexts["Found 3 subscriptions"].exists)
        tick("Corner Gym", in: app, until: app.staticTexts["Found 3. Select the ones that are yours."].exists)

        // The other charges start closed: one line says how many, and opens them in place.
        let others = app.buttons["otherChargesToggle"]
        XCTAssertTrue(others.waitForExistence(timeout: 5))
        XCTAssertEqual(others.label, "4 other charges read")
        XCTAssertEqual(others.value as? String, "Collapsed")
        XCTAssertFalse(app.buttons["screenshotRow_Starbucks Store"].exists, "closed to begin with")
        XCTAssertTrue(others.tap(until: app.staticTexts["Other charges"].exists))
        XCTAssertEqual(others.value as? String, "Expanded")

        let coffee = app.buttons["screenshotRow_Starbucks Store"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 5))
        XCTAssertFalse(coffee.isSelected, "a shop purchase starts unticked")
        for _ in 0..<4 where !coffee.isHittable { app.swipeUp() }
        XCTAssertTrue(coffee.tap(until: confirm.label == "Add 3 to my list"))
        XCTAssertTrue(coffee.isSelected)

        let done = app.buttons["screenshotDoneButton"]
        XCTAssertTrue(confirm.tap(until: done.exists))
        XCTAssertTrue(app.staticTexts["Added to your list"].exists)
        let added = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Added' AND label CONTAINS '3'"))
        XCTAssertTrue(added.firstMatch.exists, "three added")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Starbucks Store'")).firstMatch.exists)
    }

    private func launchImport(_ state: String, list: String = "--empty-demo-data") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", list, "--demo-screenshot-import=\(state)",
                               "-AppleLanguages", "(en)", "-debug_free_pro", "NO", "-debug_premium_override", "NO"]
        app.launch()
        return app
    }

    /// Opens the other charges, closed to begin with.
    private func openOtherCharges(in app: XCUIApplication) {
        let others = app.buttons["otherChargesToggle"]
        XCTAssertTrue(others.waitForExistence(timeout: 5))
        for _ in 0..<4 where !others.isHittable { app.swipeUp() }
        XCTAssertTrue(others.tap(until: app.staticTexts["Other charges"].exists))
    }

    /// Ticks a row on the review, scrolling down to it first.
    private func tick(_ name: String, in app: XCUIApplication, until arrived: @autoclosure () -> Bool) {
        let row = app.buttons["screenshotRow_\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), name)
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.tap(until: arrived()), name)
    }

    /// Seven rows on the free plan, which tracks five: the choice opens, five are added and two wait for room, and
    /// Pro is offered under Done.
    func testTickingEveryRowPastTheFreeLimitAsksWhichFiveAndKeepsTwoWaiting() {
        let app = launchImport("bank")
        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        tick("Corner Gym", in: app, until: confirm.label == "Add 3 to my list")
        openOtherCharges(in: app)
        tick("Hydro One", in: app, until: confirm.label == "Add 4 to my list")
        tick("Shell Oil", in: app, until: confirm.label == "Add 5 to my list")
        tick("Target", in: app, until: confirm.label == "Add 6 to my list")
        tick("Starbucks Store", in: app, until: confirm.label == "Add 7 to my list")

        let save = app.buttons["saveFreePickerButton"]
        XCTAssertTrue(confirm.tap(until: save.exists), "the choice of which to track opens")
        // Five come chosen, the priciest; the person swaps one of them for Spotify.
        XCTAssertEqual(save.label, "Track these 5")
        for (name, after) in [("Shell Oil", "Track these 4"), ("Spotify", "Track these 5")] {
            let row = app.buttons["freePickerRow_\(name)"]
            XCTAssertTrue(row.waitForExistence(timeout: 5), name)
            for _ in 0..<6 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.tap(until: save.label == after), name)
        }
        XCTAssertTrue(app.buttons["freePickerRow_Spotify"].isSelected)
        XCTAssertFalse(app.buttons["freePickerRow_Shell Oil"].isSelected)

        let done = app.buttons["screenshotDoneButton"]
        XCTAssertTrue(save.tap(until: done.exists))
        XCTAssertTrue(app.staticTexts["Added to your list"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Added' AND label CONTAINS '5'")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Waiting for room' AND label CONTAINS '2'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Track all with Pro"].exists, "Pro is offered below Done")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Spotify'")).firstMatch.exists, "Spotify was chosen")
    }

    /// Two of the feed's services are on the list already: Netflix at another price offers the change, Spotify at the
    /// same price has nothing to add and cannot be ticked.
    func testARowAlreadyOnTheListOffersOnlyWhatChanged() {
        let app = launchImport("bank-listed")
        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertEqual(confirm.label, "Update 1 price", "the gym starts unticked (R20)")
        tick("Corner Gym", in: app, until: confirm.label == "Add 1 & update 1")
        let netflix = app.buttons["screenshotRow_Netflix"]
        XCTAssertTrue(netflix.label.contains("Price changed"), netflix.label)
        XCTAssertTrue(netflix.isSelected)
        let spotify = app.descendants(matching: .any)["screenshotRow_Spotify"]
        XCTAssertTrue(spotify.label.contains("Already on your list"), spotify.label)
        XCTAssertFalse(spotify.isSelected)
        _ = spotify.tap(until: confirm.label != "Add 1 & update 1", within: 2)
        XCTAssertEqual(confirm.label, "Add 1 & update 1", "Spotify cannot be ticked")

        let done = app.buttons["screenshotDoneButton"]
        XCTAssertTrue(confirm.tap(until: done.exists))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Prices updated'")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Added' AND label CONTAINS '1'")).firstMatch.exists)
    }

    /// A1: a row's name and day corrected on the review are what is added. The gym is renamed "planet fitness", which the
    /// catalog writes as Planet Fitness, and its last charge is moved to today; it stays ticked, and the list gets Planet
    /// Fitness, never Corner Gym.
    func testARowsNameAndDayCorrectedOnTheReviewAreWhatIsAdded() {
        let app = launchImport("bank")
        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertEqual(confirm.label, "Add 2 to my list")
        // The person ticks the gym (a name the catalog does not know starts unticked, R20), then corrects it.
        tick("Corner Gym", in: app, until: confirm.label == "Add 3 to my list")
        let pencil = app.buttons["screenshotRowEdit_Corner Gym"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 5))
        for _ in 0..<6 where !pencil.isHittable { app.swipeUp() }
        XCTAssertEqual(pencil.label, "Correct Corner Gym")
        let save = app.buttons["priceSaveButton"]
        XCTAssertTrue(pencil.tap(until: save.exists), "the editor opens")

        // The day: cleared, then set again, which is today (a charge can be no later).
        let clear = app.buttons["Clear, Charged on"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "the row's day is a charge, and can be cleared")
        clear.tap()
        let setDate = app.buttons["Charged on, Set date"]
        XCTAssertTrue(setDate.waitForExistence(timeout: 5), "an undated row can be given a day")
        setDate.tap()

        let name = app.descendants(matching: .any)["rowEditName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        // At the field's far end, so the cursor is after the name and the deletes take it all.
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24) + "planet fitness")
        for _ in 0..<3 where !save.isHittable { app.swipeUp() }
        save.tap()

        let renamed = app.buttons["screenshotRow_Planet Fitness"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), "the catalog's own name")
        XCTAssertFalse(app.buttons["screenshotRow_Corner Gym"].exists)
        XCTAssertTrue(renamed.isSelected, "ticked as it was")
        let today = Date()
        let month = today.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "en_US")))
        let dayNumber = today.formatted(.dateTime.day().locale(Locale(identifier: "en_US")))
        XCTAssertTrue(renamed.label.contains("\(month)\u{00A0}\(dayNumber)") || renamed.label.contains("\(dayNumber)\u{00A0}\(month)"), "charged today: \(renamed.label)")
        XCTAssertEqual(confirm.label, "Add 3 to my list")

        let done = app.buttons["screenshotDoneButton"]
        XCTAssertTrue(confirm.tap(until: done.exists))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Planet Fitness'")).firstMatch.exists, "added as corrected")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Corner Gym'")).firstMatch.exists)
    }

    /// A feed with no row that looks like a subscription says so plainly, keeps its other charges closed behind one line, and
    /// offers another screenshot; a charge ticked there is added like any other.
    func testAFeedWithNoSubscriptionKeepsItsOtherChargesClosed() {
        let app = launchImport("others-only")
        XCTAssertTrue(app.staticTexts["No active subscriptions found"].waitForExistence(timeout: 10))
        let others = app.buttons["otherChargesToggle"]
        XCTAssertTrue(others.exists)
        XCTAssertEqual(others.label, "4 other charges read")
        XCTAssertFalse(app.buttons["screenshotRow_Shell Oil"].exists)
        XCTAssertTrue(app.buttons["Read another screenshot"].exists)
        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertFalse(confirm.exists, "nothing to add until a charge is ticked")
        openOtherCharges(in: app)
        tick("Shell Oil", in: app, until: confirm.exists)
        XCTAssertEqual(confirm.label, "Add 1 to my list")
        // Closed again, the tick stays.
        XCTAssertTrue(others.tap(until: !app.buttons["screenshotRow_Shell Oil"].exists))
        XCTAssertEqual(confirm.label, "Add 1 to my list")
    }

    /// An image that could not be read says so: alone, on the page of nothing found; beside others, above the slip.
    func testAnUnreadableImageIsNamed() {
        var app = launchImport("unreadable")
        XCTAssertTrue(app.staticTexts["Couldn't read that image"].waitForExistence(timeout: 10), "titled as not read, not as read and empty")
        XCTAssertTrue(app.staticTexts["Check that the photo is downloaded to this iPhone, then try again."].exists)
        XCTAssertFalse(app.staticTexts["No subscriptions found in that image"].exists)
        app.terminate()
        app = launchImport("bank-unreadable")
        XCTAssertTrue(app.staticTexts["1 image couldn't be read and was skipped."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Found 3. Select the ones that are yours."].exists)
    }

    /// After the single free screenshot import has been used, the ready screen explains the 1-import free limit,
    /// hides the free photo picker, and opens the Pausely Pro paywall listing unlimited screenshot imports.
    func testFreeScreenshotLimitPromptsProAndOpensPaywall() {
        let app = launchImport("limit")
        XCTAssertTrue(app.staticTexts["Import from screenshots"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["screenshotFreeLimitMessage"].exists)
        XCTAssertFalse(app.buttons["chooseScreenshotsButton"].exists)

        let unlock = app.buttons["unlockScreenshotProButton"]
        XCTAssertTrue(unlock.exists)
        let paywallClose = app.buttons["paywallClose"]
        XCTAssertTrue(unlock.tap(until: paywallClose.exists), "opens Pausely Pro paywall")
        XCTAssertTrue(app.staticTexts["The free plan includes 1 screenshot import. Go Pro for unlimited imports."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Unlimited screenshot imports (up to 10 at once)"].exists)
    }

    /// On the review screen right after the free screenshot import was consumed, the user can still import
    /// the subscriptions found in that screenshot, while reading additional screenshots offers Pausely Pro.
    func testReviewAfterFreeUseOffersProForAdditionalScreenshots() {
        let app = launchImport("results-limit")
        let confirm = app.buttons["confirmScreenshotImportButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertEqual(confirm.label, "Add 3 to my list")

        let readMorePro = app.buttons["readMoreScreenshotsProButton"]
        XCTAssertTrue(readMorePro.exists)
        XCTAssertFalse(app.buttons["Read another screenshot"].exists)

        let paywallClose = app.buttons["paywallClose"]
        XCTAssertTrue(readMorePro.tap(until: paywallClose.exists), "Read more with Pro opens paywall")
        XCTAssertTrue(app.staticTexts["Unlimited screenshot imports (up to 10 at once)"].waitForExistence(timeout: 5))
    }
}
