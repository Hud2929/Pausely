import XCTest

/// The cancel screen as a person walks it: who bills decides the steps and what the button opens, a number is
/// called or its page opened, and "I cancelled it" ends on the receipt. Demo lists only; nothing is saved.
@MainActor
final class CancelGuideUITests: XCTestCase {

    private var app: XCUIApplication!

    private func open(_ name: String, list: String = "--fresh-demo-data") {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", list, "--demo-cancel=\(name)", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(main.waitForExistence(timeout: 15), "the cancel screen for \(name)")
        XCTAssertTrue(app.staticTexts["Cancel \(name)"].exists, "and for \(name), not another service")
        keep("\(name)")
    }

    private var main: XCUIElement { app.buttons["openCancellationPageButton"] }

    private func says(_ words: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists
    }

    /// Chooses who bills, scrolling to the question first, and waits for what the button then opens.
    private func pay(_ store: String, thenButton label: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["paidThrough_\(store)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), store, file: file, line: line)
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.tap(until: main.label == label), "\(store): the button says \(main.label)", file: file, line: line)
        XCTAssertTrue(row.isSelected, "\(store) is ticked", file: file, line: line)
        keep(store)
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testWhoBillsDecidesTheStepsAndTheButton() {
        open("Peloton")
        XCTAssertEqual(main.label, "Open your account page")
        pay("Amazon", thenButton: "Open your subscriptions")
        XCTAssertTrue(says("Open “Your Memberships & Subscriptions”."), "not a video: Amazon's memberships")
        XCTAssertFalse(app.buttons["draftCancelEmailButton"].exists, "Peloton can't cancel what Amazon bills")
        pay("Google Play", thenButton: "Open Google Play subscriptions")
        pay("Apple", thenButton: "Open your subscriptions")
        XCTAssertTrue(says("Open Settings and tap your name."))
        XCTAssertFalse(says("Your Memberships & Subscriptions"), "Amazon's steps are gone")
        pay("service", thenButton: "Open your account page")
        XCTAssertFalse(says("Open Settings and tap your name."))
    }

    func testAVideoServiceThroughAmazonGoesToPrimeVideo() {
        open("Disney+", list: "--varied-demo-data")
        pay("Amazon", thenButton: "Open your subscriptions")
        XCTAssertTrue(says("Open “Subscriptions”."))
        XCTAssertFalse(says("Your Memberships & Subscriptions"))
    }

    /// The simulator has no phone, as an iPad has none: the tap opens the company's page instead of nothing.
    func testAServiceCancelledByPhoneIsCalledOrItsPageOpened() {
        open("ADT")
        XCTAssertTrue(main.label.contains("1-800-238-2727"), main.label)
        XCTAssertTrue(app.buttons["openGuidePageRow"].exists, "its page stays within reach")
        XCTAssertTrue(main.tap(until: !main.isHittable), "the page opens over the screen")
        keep("ADT page")
    }

    /// Closing the account deletes the backups: said before the first step.
    func testWhatIsDeletedIsSaidBeforeTheSteps() {
        open("Backblaze Personal Backup")
        XCTAssertTrue(app.staticTexts["erasesWarning"].exists)
        open("Netflix")
        XCTAssertFalse(app.staticTexts["erasesWarning"].exists)
    }

    /// Alo Moves charges nobody again: its website, and no letter about cancelling to pay Pro for.
    func testNothingToCancelOffersNoLetterAboutCancelling() {
        open("Alo Moves")
        XCTAssertEqual(main.label, "Open website")
        XCTAssertFalse(app.buttons["draftCancelEmailButton"].exists)
        XCTAssertTrue(app.buttons["requestRefundButton"].exists, "a charge that came anyway can still be asked back")
    }

    /// The address its guide gives is in the letter, for anyone to see before sending it.
    func testTheLetterIsAddressed() {
        open("Better Stack")
        XCTAssertTrue(main.label.contains("hello@betterstack.com"), main.label)
        let letter = app.buttons["draftCancelEmailButton"]
        for _ in 0..<4 where !letter.isHittable { app.swipeUp() }
        XCTAssertTrue(letter.tap(until: app.buttons["emailDraftCloseButton"].exists))
        XCTAssertTrue(app.descendants(matching: .any)["emailDraftRecipient"].firstMatch.label.contains("hello@betterstack.com"))
        keep("Letter")
    }

    func testCancelledEndsOnTheReceipt() {
        open("Netflix")
        XCTAssertEqual(main.label, "Open cancellation page")
        let done = app.buttons["cancelDoneButton"]
        XCTAssertTrue(app.buttons["iCancelledItButton"].tap(until: done.exists))
        keep("Netflix cancelled")
    }
}
