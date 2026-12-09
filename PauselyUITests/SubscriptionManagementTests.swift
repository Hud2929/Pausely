import XCTest

/// Adding from the catalog and removing from a subscription's own screen, on the demo list
/// (`--fresh-demo-data` starts from it on every launch and never writes to the cloud).
@MainActor
final class SubscriptionManagementTests: XCTestCase {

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

    private func card(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }

    func testAddOpensTheCatalog() {
        let add = app.buttons["addSubscriptionButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        let search = app.textFields["catalogSearchField"]
        XCTAssertTrue(add.tap(until: search.exists), "the catalog opens, ready to search")

        // Category pills are sorted A–Z (AI & creativity before Business).
        let aiPill = app.buttons["categoryPill_aiTools"]
        let businessPill = app.buttons["categoryPill_business"]
        XCTAssertTrue(aiPill.waitForExistence(timeout: 5))
        XCTAssertTrue(businessPill.waitForExistence(timeout: 5))
        XCTAssertLessThan(aiPill.frame.minX, businessPill.frame.minX, "AI & creativity pill comes before Business pill")

        let onePass = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "1Password Business")).firstMatch
        let eightByEight = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "8x8")).firstMatch
        let activeCampaign = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "ActiveCampaign")).firstMatch
        // The Business pill is half off the screen's edge on a 6.3-inch iPhone: its visible part is tapped.
        businessPill.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        XCTAssertTrue(onePass.waitForExistence(timeout: 5), "tapping Business shows A–Z business services")
        XCTAssertTrue(eightByEight.waitForExistence(timeout: 5))
        XCTAssertTrue(activeCampaign.waitForExistence(timeout: 5))
        XCTAssertLessThan(onePass.frame.minY, eightByEight.frame.minY, "1Password Business appears before 8x8")
        XCTAssertLessThan(eightByEight.frame.minY, activeCampaign.frame.minY, "8x8 appears before ActiveCampaign")
    }

    func testSubscriptionsTabListsNeedsDecisionThenActiveInAlphabeticalOrder() {
        // `--fresh-demo-data` puts Apple One (+2d) in Needs a decision, and ChatGPT Plus, Netflix,
        // Notion, Peloton, Spotify, YouTube Premium in Active.
        let appleOne = card("Apple One")
        let chatGPT = card("ChatGPT Plus")
        let netflix = card("Netflix")
        let notion = card("Notion")
        let peloton = card("Peloton")
        let spotify = card("Spotify")

        for row in [appleOne, chatGPT, netflix, notion, peloton, spotify] {
            XCTAssertTrue(row.waitForExistence(timeout: 10), "expected demo subscription row to exist")
        }
        XCTAssertLessThan(appleOne.frame.minY, chatGPT.frame.minY, "Needs a decision comes above Active")
        XCTAssertLessThan(chatGPT.frame.minY, netflix.frame.minY, "ChatGPT Plus comes before Netflix")
        XCTAssertLessThan(netflix.frame.minY, notion.frame.minY, "Netflix comes before Notion")
        XCTAssertLessThan(notion.frame.minY, peloton.frame.minY, "Notion comes before Peloton")
        XCTAssertLessThan(peloton.frame.minY, spotify.frame.minY, "Peloton comes before Spotify")
    }

    func testSortModesAndNeedsDecisionList() {
        // Tapping "Needs a decision" opens the focused list of pending items with direct Decide actions.
        let header = app.buttons["needsDecisionHeaderButton"]
        XCTAssertTrue(header.waitForExistence(timeout: 10), "Needs a decision header is tappable")
        let appleOneRow = app.buttons["needsDecisionRow_Apple One"]
        XCTAssertTrue(header.tap(until: appleOneRow.exists, within: 8), "tapping Needs a decision opens the pending list")
        let done = app.buttons["needsDecisionDoneButton"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.tap(until: !done.exists, within: 5), "Done closes the Needs a decision sheet")

        // By cost sorts highest monthly cost first (Peloton $44 before ChatGPT Plus $20 before Netflix $15.49).
        let byCost = app.buttons["listModeByCost"]
        XCTAssertTrue(byCost.waitForExistence(timeout: 5))
        byCost.tap()
        let peloton = card("Peloton")
        let chatGPT = card("ChatGPT Plus")
        let netflix = card("Netflix")
        XCTAssertTrue(peloton.waitForExistence(timeout: 5))
        XCTAssertTrue(chatGPT.waitForExistence(timeout: 5))
        XCTAssertTrue(netflix.waitForExistence(timeout: 5))
        XCTAssertLessThan(peloton.frame.minY, chatGPT.frame.minY, "Peloton ($44) comes before ChatGPT Plus ($20)")
        XCTAssertLessThan(chatGPT.frame.minY, netflix.frame.minY, "ChatGPT Plus ($20) comes before Netflix ($15.49)")

        // Annual vs. monthly, By category, and By card each have dedicated sort buttons and keep the
        // tappable Needs a decision banner on top.
        let annualMonthly = app.buttons["listModeAnnualMonthly"]
        XCTAssertTrue(annualMonthly.waitForExistence(timeout: 5))
        let banner = app.buttons["needsDecisionBannerButton"]
        XCTAssertTrue(annualMonthly.tap(until: banner.exists, within: 6), "Annual vs. monthly surfaces the Needs a decision banner")
        XCTAssertTrue(app.buttons["cadenceAnnual"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["cadenceMonthly"].waitForExistence(timeout: 5))

        let byCategory = app.buttons["listModeByCategory"]
        XCTAssertTrue(byCategory.waitForExistence(timeout: 5))
        byCategory.tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "By category keeps the Needs a decision banner")

        let byCard = app.buttons["listModeByCard"]
        XCTAssertTrue(byCard.waitForExistence(timeout: 5))
        byCard.tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "By card keeps the Needs a decision banner")
    }

    func testRemovingASubscriptionTakesItOffTheList() {
        let netflix = card("Netflix")
        XCTAssertTrue(netflix.waitForExistence(timeout: 10), "the demo list starts with Netflix")
        let remove = app.buttons["removeSubscriptionButton"]
        XCTAssertTrue(netflix.tap(until: remove.exists), "a row opens the subscription's screen")
        for _ in 0..<6 where !remove.isHittable { app.swipeUp() }
        let confirm = app.buttons["Remove"]
        XCTAssertTrue(remove.tap(until: confirm.exists), "removing asks first")
        confirm.tap()

        // Offline-first: it's removed on this iPhone and queued for sync, with no error.
        XCTAssertFalse(app.alerts["Something went wrong"].waitForExistence(timeout: 2), "removing offline is not an error")
        XCTAssertTrue(waitUntilGone(netflix, timeout: 5), "Netflix leaves the list")
        XCTAssertTrue(card("Spotify").exists, "the rest of the list stays")
    }

    func testSwipingLeftRemovesOnlyAfterAsking() {
        let spotify = card("Spotify")
        XCTAssertTrue(spotify.waitForExistence(timeout: 10))
        // The screenshot card heads the list (1.0.10), so Spotify can start under the tab bar, where a
        // swipe moves the tab instead of the row: bring the row up first.
        let tabBar = app.tabBars.firstMatch
        for _ in 0..<4 where spotify.frame.maxY > tabBar.frame.minY - 8 { app.swipeUp() }

        // Keep: nothing changes. On iOS 26 the question is a popover with no Keep button; tapping
        // outside it keeps the subscription. Earlier versions show an action sheet with Keep.
        let question = app.staticTexts["Remove \"Spotify\"?"]
        // By its identifier: a button that has one is no longer found by its label.
        let swipeRemove = app.buttons["swipeRemove"].firstMatch
        // A swipe made as the tab is still settling can be taken back, as a tap can (`tap(until:)`):
        // one more, and a row that offers nothing still fails.
        spotify.swipeLeft()
        if !swipeRemove.waitForExistence(timeout: 3) { spotify.swipeLeft() }
        XCTAssertTrue(swipeRemove.waitForExistence(timeout: 3), "swiping left offers Remove")
        XCTAssertTrue(swipeRemove.tap(until: question.exists, within: 6), "removing asks first")
        let keep = app.buttons["Keep"]
        // A tap outside the popover can be taken back under load, as any tap can: once more.
        let decline = keep.exists ? keep : app.otherElements["PopoverDismissRegion"].firstMatch
        XCTAssertTrue(decline.tap(until: !question.exists, within: 3), "declining closes the question")
        XCTAssertTrue(spotify.waitForExistence(timeout: 3), "declining leaves it on the list")

        // Remove: it leaves the list.
        spotify.swipeLeft()
        if !swipeRemove.waitForExistence(timeout: 3) { spotify.swipeLeft() }
        XCTAssertTrue(swipeRemove.waitForExistence(timeout: 3))
        XCTAssertTrue(swipeRemove.tap(until: question.exists, within: 6))
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Remove'")).allElementsBoundByIndex.last
        XCTAssertNotNil(confirm)
        confirm?.tap()
        XCTAssertFalse(app.alerts["Something went wrong"].waitForExistence(timeout: 2))
        XCTAssertTrue(waitUntilGone(spotify, timeout: 5), "Spotify leaves the list")
    }

    func testSwipingRightOpensTheDetails() {
        let netflix = card("Netflix")
        XCTAssertTrue(netflix.waitForExistence(timeout: 10))
        netflix.swipeRight()
        let details = app.buttons["Details"]
        let screen = app.buttons["removeSubscriptionButton"]
        // A swipe that brought neither (taken back under load, as a tap can be): one more.
        if !details.waitForExistence(timeout: 2), !screen.exists, netflix.isHittable { netflix.swipeRight() }
        // A short swipe shows the button; a long one opens the screen.
        if details.waitForExistence(timeout: 2) { XCTAssertTrue(details.tap(until: screen.exists, within: 8), "Details opens the screen") }
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "the subscription's screen opens")
    }

    // MARK: - Editing (the owner: "edit the save button wont work", 2026-12-06)

    /// Netflix's edit sheet, opened from its row as a person opens it. Returns its Save.
    private func openNetflixsEditSheet() -> XCUIElement {
        let netflix = card("Netflix")
        XCTAssertTrue(netflix.waitForExistence(timeout: 10), "the demo list starts with Netflix")
        let edit = app.buttons["editSubscriptionButton"]
        XCTAssertTrue(netflix.tap(until: edit.exists), "a row opens the subscription's screen")
        let save = app.buttons["editSaveButton"]
        XCTAssertTrue(edit.tap(until: save.exists), "Edit opens the edit sheet")
        XCTAssertFalse(save.isEnabled, "Save waits for a change")
        return save
    }

    /// A field of the edit sheet, typed into with the keyboard: the end of what it holds is tapped, so
    /// what is typed goes after it.
    private func type(_ text: String, into id: String) {
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND (elementType == %d OR elementType == %d)", id,
                                                                         XCUIElement.ElementType.textField.rawValue,
                                                                         XCUIElement.ElementType.textView.rawValue)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "\(id) is on the edit sheet")
        // Clear of the bottom edge too: the note sits at the foot of the sheet, where a tap was taken
        // by the edge and the field never took the keyboard.
        let bottom = app.windows.firstMatch.frame.maxY - 120
        for _ in 0..<6 where !field.isHittable || field.frame.maxY > bottom { app.swipeUp() }
        let end = field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5))
        end.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { end.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "\(id) takes the keyboard")
        field.typeText(text)
    }

    /// Saves with the keyboard still up, and expects the sheet to close on the screen showing `shown`.
    private func saveAndFind(_ save: XCUIElement, _ shown: String) {
        XCTAssertTrue(save.isEnabled, "what was typed is a change, so Save can be pressed")
        XCTAssertTrue(save.tap(until: !save.exists, within: 8), "Save closes the edit sheet")
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", shown)).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "the subscription's screen shows \"\(shown)\"")
    }

    func testSavingAnEditKeepsTheNoteTyped() {
        let save = openNetflixsEditSheet()
        type("Shared with Sam", into: "editNotesField")
        saveAndFind(save, "Shared with Sam")
    }

    func testSavingAnEditKeepsTheCardTyped() {
        let save = openNetflixsEditSheet()
        type("Visa 4242", into: "editPaymentMethodField")
        saveAndFind(save, "Visa 4242")
    }

    func testSavingAnEditKeepsTheNameTyped() {
        let save = openNetflixsEditSheet()
        type(" Family", into: "editNameField")
        saveAndFind(save, "Netflix Family")
    }

    func testSavingAnEditKeepsTheAmountTyped() {
        let save = openNetflixsEditSheet()
        type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "17.99", into: "editAmountField")
        saveAndFind(save, "17.99")
    }

    /// The keyboard put away with Done first, then Save.
    func testSavingAnEditAfterDoneKeepsTheNote() {
        let save = openNetflixsEditSheet()
        type("Promo ends in May", into: "editNotesField")
        let done = app.toolbars.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Done is over the keyboard")
        XCTAssertTrue(done.tap(until: !app.keyboards.firstMatch.exists), "Done puts the keyboard away from the note")
        saveAndFind(save, "Promo ends in May")
    }

    /// A choice from a menu, with no keyboard at all.
    func testSavingAnEditKeepsTheBillingCycleChosen() {
        let save = openNetflixsEditSheet()
        let cycle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Billing cycle")).firstMatch
        let yearly = app.buttons["Yearly"]
        XCTAssertTrue(cycle.tap(until: yearly.exists), "the billing cycle offers its choices")
        XCTAssertTrue(yearly.tap(until: !yearly.exists), "Yearly is chosen")
        saveAndFind(save, "Billing cycle, Yearly")
    }

    /// The renewal day taken off.
    func testSavingAnEditKeepsTheRenewalDayCleared() {
        let save = openNetflixsEditSheet()
        let clear = app.buttons["Clear, Next renewal"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "Netflix's renewal day can be taken off")
        XCTAssertTrue(clear.tap(until: save.isEnabled), "taking the day off is a change")
        saveAndFind(save, "Next renewal, Not set")
    }
}
