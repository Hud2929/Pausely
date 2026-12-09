import XCTest

/// With subscriptions on the list, screenshot import is found without hunting (the owner, 2026-12-07): on Home
/// under the total, at the head of the Subscriptions tab in the same words, and first on the + page. Each opens
/// the import at its guide to Apple's list of subscriptions. The free plan's one import is not yet spent here.
final class ScreenshotImportEntryUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// `list`: the demo list to start from (the varied one is long enough for the list's search field).
    private func launch(list: String = "--fresh-demo-data") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", list, "-AppleLanguages", "(en)",
                               "-free_screenshot_imports_used", "0"]
        app.launch()
        return app
    }

    /// The entry reads as the import's name and opens the import at step 1 of its guide.
    private func opensTheGuide(_ app: XCUIApplication, _ entry: XCUIElement, _ place: String) {
        XCTAssertTrue(entry.label.hasPrefix("Import from screenshots"), "\(place) says \"\(entry.label)\"")
        let openApple = app.buttons["openAppleSubscriptionsButton"]
        XCTAssertTrue(entry.tap(until: openApple.exists, within: 10), "\(place)'s entry did not open the guide to Apple's list")
        XCTAssertTrue(app.buttons["chooseScreenshotsButton"].exists, "the guide's step 3 is there too")
    }

    func testHomeWithAListOffersScreenshotImportUnderTheTotal() {
        let app = launch()
        let total = app.staticTexts["spendTotal"]
        XCTAssertTrue(total.waitForExistence(timeout: 20), "Home did not open with a list")
        let entry = app.buttons["homeImportScreenshotsButton"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "Home with a list offers no screenshot import")
        XCTAssertTrue(entry.isHittable, "it is on the first screen, without scrolling")
        XCTAssertGreaterThan(entry.frame.minY, total.frame.maxY, "under the total, not above the money")
        // Until something has been added from a screenshot it is a card (the owner, 2026-12-08: "even more
        // prominent"), taller than a row and still short enough to leave what is due on the first screen.
        XCTAssertGreaterThan(entry.frame.height, 64, "a card, not a one-line row")
        XCTAssertLessThan(entry.frame.height, 170, "the card pushes the money below it down by no more")
        opensTheGuide(app, entry, "Home")
    }

    func testTheSubscriptionsTabOffersTheSameEntryAtTheHeadOfTheList() {
        let app = launch(list: "--varied-demo-data")
        XCTAssertTrue(app.tab("tabSubscriptions").waitForExistence(timeout: 20))
        let entry = app.buttons["listImportScreenshotsButton"]
        XCTAssertTrue(app.tab("tabSubscriptions").tap(until: entry.exists, within: 10), "the list offers no screenshot import")
        XCTAssertTrue(entry.isHittable)

        // A search puts what matches first, and clearing it brings the entry back.
        let search = app.textFields["subscriptionSearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "a list this long has its search field")
        XCTAssertTrue(search.tap(until: (search.value(forKey: "hasKeyboardFocus") as? Bool) == true, within: 4))
        search.typeText("Net")
        XCTAssertTrue(entry.waitForNonExistence(timeout: 5), "the entry stays over search results")
        search.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "the entry did not come back after the search was cleared")
        opensTheGuide(app, entry, "Subscriptions")
    }

    func testThePlusPageLeadsWithScreenshotImport() {
        let app = launch()
        let plus = app.buttons["homeAddButton"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        let search = app.textFields["catalogSearchField"]
        XCTAssertTrue(plus.tap(until: search.exists, within: 10), "+ did not open the catalog")
        let entry = app.buttons["browserScreenshotImport"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "the + page offers no screenshot import")
        XCTAssertLessThanOrEqual(entry.frame.maxY, search.frame.minY, "screenshot import comes before the search")
        opensTheGuide(app, entry, "The + page")
    }
}
