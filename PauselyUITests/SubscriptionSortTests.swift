import XCTest

/// The Subscriptions list sorted by payment type and by cost, with each mode's two small buttons
/// (the owner, 2026-12-06: "When you filter by cost it needs to sort the list alpha or by spend. By card
/// should be by payment type and needs sorting").
@MainActor
final class SubscriptionSortTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "-AppleLanguages", "(en)"]
        app.launch()
        let tab = app.tab("tabSubscriptions")
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        XCTAssertTrue(tab.tap(until: tab.isSelected), "the list's tab opens")
    }

    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// `names` that are on screen, top to bottom as drawn.
    private func order(_ names: [String]) -> [String] {
        names.map { ($0, row($0)) }
            .filter { $0.1.exists }
            .sorted { $0.1.frame.minY < $1.1.frame.minY }
            .map(\.0)
    }

    /// Group titles top to bottom: a group's title is a header made of its name and its total.
    private func groupOrder(_ titles: [String]) -> [String] {
        titles.map { title in
            (title, app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title + ",")).firstMatch)
        }
        .filter { $0.1.exists }
        .sorted { $0.1.frame.minY < $1.1.frame.minY }
        .map(\.0)
    }

    /// Gives a subscription a payment method from the chips under "Billed to" (Apple, Google Play and
    /// Amazon are always offered; nothing is typed), and makes it yearly if asked.
    private func pay(_ name: String, with method: String, yearly: Bool = false) {
        let listRow = row(name)
        for _ in 0..<6 where !listRow.isHittable { app.swipeUp() }
        let edit = app.buttons["editSubscriptionButton"]
        XCTAssertTrue(listRow.tap(until: edit.exists), "\(name) opens")
        let save = app.buttons["editSaveButton"]
        XCTAssertTrue(edit.tap(until: save.exists), "its edit sheet opens")
        if yearly {
            let cycle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Billing cycle")).firstMatch
            XCTAssertTrue(cycle.tap(until: app.buttons["Yearly"].exists))
            XCTAssertTrue(app.buttons["Yearly"].tap(until: !app.buttons["Yearly"].exists))
        }
        let chip = app.buttons.matching(NSPredicate(format: "label == %@", method)).firstMatch
        let bottom = app.windows.firstMatch.frame.maxY - 120
        for _ in 0..<6 where !chip.isHittable || chip.frame.maxY > bottom { app.swipeUp() }
        XCTAssertTrue(chip.tap(until: chip.isSelected), "\(method) is chosen")
        XCTAssertTrue(save.tap(until: !save.exists, within: 8), "Save closes the sheet")
        let done = app.buttons["subscriptionDoneButton"]
        XCTAssertTrue(done.tap(until: !done.exists), "back to the list")
    }

    /// By payment type: Netflix ($15.99) on Amazon, Spotify ($10.99) and Notion ($10 a year) on Apple,
    /// Peloton ($44) and ChatGPT Plus ($20) on Google Play. A–Z and by spend give different orders.
    func testByPaymentTypeSortsItsGroupsAndRowsAZOrBySpend() {
        pay("Netflix", with: "Amazon")
        pay("Spotify", with: "Apple")
        pay("Notion", with: "Apple", yearly: true)
        pay("Peloton", with: "Google Play")
        pay("ChatGPT Plus", with: "Google Play")

        for _ in 0..<6 where !app.buttons["listModeByCard"].isHittable { app.swipeDown() }
        let byCard = app.buttons["listModeByCard"]
        let azButton = app.buttons["groupSortAZ"]
        XCTAssertTrue(byCard.tap(until: azButton.exists), "By payment type shows its two buttons")
        let spendButton = app.buttons["groupSortCost"]
        XCTAssertTrue(azButton.isHittable && spendButton.isHittable, "both on screen")
        shot("by payment type, A-Z")
        let groups = ["Amazon", "Apple", "Google Play"]
        XCTAssertEqual(groupOrder(groups), ["Amazon", "Apple", "Google Play"], "A–Z: groups by name")
        XCTAssertEqual(order(["ChatGPT Plus", "Peloton"]), ["ChatGPT Plus", "Peloton"], "A–Z: rows by name")
        XCTAssertEqual(order(["Notion", "Spotify"]), ["Notion", "Spotify"])

        XCTAssertTrue(spendButton.tap(until: spendButton.isSelected), "By spend is chosen")
        shot("by payment type, by spend")
        XCTAssertEqual(groupOrder(groups), ["Google Play", "Amazon", "Apple"], "by spend: the group costing most first")
        XCTAssertEqual(order(["ChatGPT Plus", "Peloton"]), ["Peloton", "ChatGPT Plus"], "by spend: rows costing most first")
        XCTAssertEqual(order(["Notion", "Spotify"]), ["Spotify", "Notion"], "$10 a year is less than $10.99 a month")

        XCTAssertTrue(azButton.tap(until: azButton.isSelected))
        XCTAssertEqual(groupOrder(groups), ["Amazon", "Apple", "Google Play"], "and back to A–Z")
    }

    /// By cost lists by spend at first, and A–Z on asking, inside the same groups.
    func testByCostListsBySpendOrAZ() {
        let byCost = app.buttons["listModeByCost"]
        let spend = app.buttons["costSortSpend"]
        XCTAssertTrue(byCost.tap(until: spend.exists), "By cost shows its two buttons")
        XCTAssertTrue(spend.isSelected, "by spend at first")
        let active = ["ChatGPT Plus", "Netflix", "Peloton", "Spotify"]
        XCTAssertEqual(order(active), ["Peloton", "ChatGPT Plus", "Netflix", "Spotify"], "costing most first")
        shot("by cost, by spend")

        let azButton = app.buttons["costSortAZ"]
        XCTAssertTrue(azButton.tap(until: azButton.isSelected), "A–Z is chosen")
        XCTAssertEqual(order(active), ["ChatGPT Plus", "Netflix", "Peloton", "Spotify"], "by name")
        shot("by cost, A-Z")
    }
}
