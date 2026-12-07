import XCTest

/// Deleting a category the person made: at once when nothing uses it, refused with how many use it
/// otherwise (the owner, 2026-12-06: "You should allow delete if the category is not used. If it's used
/// and you try to delete it it should say you have x items using this category").
@MainActor
final class CategoryManagementTests: XCTestCase {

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

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private var categoryMenu: XCUIElement { app.buttons["categoryPickerButton"] }

    private func openNetflixsEditSheet() -> XCUIElement {
        let netflix = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Netflix,")).firstMatch
        XCTAssertTrue(netflix.waitForExistence(timeout: 10))
        let edit = app.buttons["editSubscriptionButton"]
        XCTAssertTrue(netflix.tap(until: edit.exists), "Netflix opens")
        let save = app.buttons["editSaveButton"]
        XCTAssertTrue(edit.tap(until: save.exists), "its edit sheet opens")
        return save
    }

    /// Category → "Create your own" → the name, saved as a category of the person's own.
    private func createCategory(_ name: String) {
        for _ in 0..<6 where !categoryMenu.isHittable { app.swipeUp() }
        let create = app.buttons["Create your own"]
        XCTAssertTrue(categoryMenu.tap(until: create.exists), "the category menu opens")
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'customCategoryField' AND elementType == %d",
                                                                         XCUIElement.ElementType.textField.rawValue)).firstMatch
        XCTAssertTrue(create.tap(until: field.exists), "a name can be typed")
        let end = field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) { end.tap() }
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { end.tap() }
        field.typeText(name)
        let saveName = app.buttons["saveCustomCategoryButton"]
        XCTAssertTrue(saveName.tap(until: !field.exists), "the category is saved and chosen")
    }

    /// Category → "Manage categories".
    private func manageCategories() {
        for _ in 0..<6 where !categoryMenu.isHittable { app.swipeUp() }
        let manage = app.buttons["Manage categories"]
        XCTAssertTrue(categoryMenu.tap(until: manage.exists), "the category menu offers to manage them")
        XCTAssertTrue(manage.tap(until: app.buttons["categoriesDoneButton"].exists), "the categories page opens")
    }

    func testACategoryIsDeletedWhenUnusedAndRefusedWithItsCountWhenUsed() {
        // Unused: made on the form but not saved onto Netflix, so nothing uses it yet.
        let save = openNetflixsEditSheet()
        createCategory("Garden Club")
        manageCategories()
        let gardenRow = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Garden Club,")).firstMatch
        XCTAssertTrue(gardenRow.waitForExistence(timeout: 5))
        XCTAssertTrue(gardenRow.label.contains("0 subscriptions"), "nothing uses it: \(gardenRow.label)")
        let deleteGarden = app.buttons["deleteCategory_Garden Club"]
        XCTAssertTrue(deleteGarden.tap(until: !gardenRow.exists), "an unused category is deleted at once")
        XCTAssertFalse(app.staticTexts["categoryInUseProblem"].exists, "and nothing is refused")
        let done = app.buttons["categoriesDoneButton"]
        XCTAssertTrue(done.tap(until: !done.exists))
        XCTAssertTrue(categoryMenu.label.hasSuffix("Create your own"), "the form lets go of the deleted choice: \(categoryMenu.label)")

        // In use: saved onto Netflix, then refused with the count.
        createCategory("Streaming Club")
        XCTAssertTrue(save.tap(until: !save.exists, within: 8), "Netflix is saved in Streaming Club")
        XCTAssertTrue(app.buttons["editSubscriptionButton"].tap(until: save.exists), "its edit sheet opens again")
        manageCategories()
        let streamingRow = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Streaming Club,")).firstMatch
        XCTAssertTrue(streamingRow.waitForExistence(timeout: 5))
        XCTAssertTrue(streamingRow.label.contains("1 subscription"), "Netflix uses it: \(streamingRow.label)")
        let problem = app.descendants(matching: .any)["categoryInUseProblem"]
        XCTAssertTrue(app.buttons["deleteCategory_Streaming Club"].tap(until: problem.exists), "deleting it is refused")
        XCTAssertTrue(problem.label.contains("1 subscription uses this category. Move it to another category, then you can delete it."),
                      "it says how many use it and what to do: \(problem.label)")
        XCTAssertTrue(streamingRow.exists, "and the category stays")
        shot("category in use")
    }
}
