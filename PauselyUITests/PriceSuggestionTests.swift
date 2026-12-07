import XCTest

/// Adding from the catalog offers the plans the service's own page lists, in the currency the form is
/// in: Netflix in Korean won shows its three plans in won, tapping one fills the amount, and 13500
/// typed is read as 13,500 won.
@MainActor
final class PriceSuggestionTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A person in the US who pays in won (`--demo-currency=KRW`), with Pro so the catalog opens a
    /// service's sheet whatever the list holds. A test cannot scroll the sheet's own currency menu down
    /// to won: a test's swipe in an open menu picks the row under it, so the sheet starts in won.
    func testNetflixInWonOffersItsPlansAndATapFillsTheAmount() {
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-pro", "--demo-currency=KRW",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tab = app.tab("tabSubscriptions")
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        XCTAssertTrue(tab.tap(until: tab.isSelected), "the list's tab opens")
        let open = app.buttons["addSubscriptionButton"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let search = app.textFields["catalogSearchField"]
        XCTAssertTrue(open.tap(until: search.exists), "the catalog opens")
        XCTAssertTrue(search.tap(until: self.app.keyboards.firstMatch.exists))
        search.typeText("Netflix")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Netflix")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Netflix is found")
        let amount = app.textFields["tierAmountField"]
        XCTAssertTrue(row.tap(until: amount.exists, within: 8), "its sheet opens")
        XCTAssertTrue(app.buttons["Currency, KRW"].waitForExistence(timeout: 5), "the sheet is in won")

        // Netflix's Korean page: three plans, none marked as the usual one, so nothing is filled in.
        let standard = app.buttons["planChoice_1"]
        XCTAssertTrue(standard.waitForExistence(timeout: 5), "the plans are offered")
        XCTAssertTrue(app.buttons["planChoice_0"].label.contains("₩7,000 a month"), app.buttons["planChoice_0"].label)
        XCTAssertTrue(standard.label.hasPrefix("Standard"), standard.label)
        XCTAssertFalse(standard.label.contains("스탠다드"), "a reader of English sees the plans as the research named them")
        XCTAssertTrue(standard.label.contains("₩13,500 a month"), standard.label)
        XCTAssertTrue(app.buttons["planChoice_2"].label.contains("₩17,000 a month"), app.buttons["planChoice_2"].label)
        XCTAssertTrue(app.staticTexts["priceSourceLine"].label.contains("help.netflix.com"), "it says where the prices were read")
        XCTAssertFalse(app.buttons["tierAddButton"].isEnabled, "nothing is filled in until a plan is picked or typed")
        attach("netflix-krw-plans")

        XCTAssertTrue(standard.tap(until: (amount.value as? String) == "13500"), "tapping Standard fills 13500")
        XCTAssertTrue(standard.isSelected, "and ticks it")
        XCTAssertTrue(app.buttons["tierAddButton"].isEnabled)
        attach("netflix-krw-picked")

        // Typed by hand, 13500 is 13,500 won: the Standard row is ticked again for it.
        let premium = app.buttons["planChoice_2"]
        XCTAssertTrue(premium.tap(until: (amount.value as? String) == "17000"))
        XCTAssertFalse(standard.isSelected)
        XCTAssertTrue(amount.tap(until: self.app.keyboards.firstMatch.exists))
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "13500")
        XCTAssertEqual(amount.value as? String, "13500")
        XCTAssertTrue(standard.isSelected, "13500 typed is read as 13,500 won")
    }

    /// Won can be chosen where the display currency is: the Settings list finds it by its name.
    func testWonIsInTheCurrencyList() {
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-settings=currency",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let search = app.textFields["currencySearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(search.tap(until: self.app.keyboards.firstMatch.exists))
        search.typeText("won")
        let won = app.descendants(matching: .any)["currency-KRW"]
        XCTAssertTrue(won.waitForExistence(timeout: 5), "searching \"won\" finds the Korean won")
        XCTAssertTrue(won.label.contains("South Korean Won"), won.label)
        attach("settings-currency-won")
    }
}
