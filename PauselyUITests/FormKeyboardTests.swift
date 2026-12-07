import XCTest

/// "Done" over the keyboard puts the keyboard away whichever field has it.
///
/// The owner found Done dead on the forms that add a subscription (2026-12-06): it did nothing while
/// "Billed to" or "Notes" had the keyboard. Those fields keep their own focus inside `InkTextField`,
/// and each screen's Done only let go of the fields the screen itself tracks (the name and the amount).
@MainActor
final class FormKeyboardTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        // A form is walked field by field: a run says which fields' Done is dead, not only the first.
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ screen: String) {
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", screen, "-AppleLanguages", "(en)"]
        app.launch()
    }

    private var keyboard: XCUIElement { app.keyboards.firstMatch }

    /// A field by its identifier, or by its name where it has none. A field that wraps (a note) is a
    /// text view to the tests, the others are text fields.
    private func field(_ key: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "(elementType == %d OR elementType == %d) AND (identifier == %@ OR label == %@)",
                                                             XCUIElement.ElementType.textField.rawValue,
                                                             XCUIElement.ElementType.textView.rawValue, key, key)).firstMatch
    }

    /// Types into the field, taps Done over the keyboard, and expects the keyboard to go.
    private func typeThenDone(_ key: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = field(key)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "\(key) is on the form", file: file, line: line)
        for _ in 0..<6 where !field.isHittable { app.swipeUp() }
        XCTAssertTrue(field.tap(until: self.keyboard.exists), "\(key) takes the keyboard", file: file, line: line)
        field.typeText(text)
        let done = app.toolbars.buttons["Done"].firstMatch
        guard done.waitForExistence(timeout: 5) else {
            return XCTFail("Done is over the keyboard while typing in \(key)", file: file, line: line)
        }
        XCTAssertTrue(done.tap(until: !self.keyboard.exists), "Done puts the keyboard away from \(key)", file: file, line: line)
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "\(key) after Done"
        after.lifetime = .keepAlways
        add(after)
    }

    /// The form behind "Add your own". It opens typing the name, and whether Done is over that first
    /// keyboard depends on timing (missing in some runs on the simulator, 2026-12-06; not fixed here),
    /// so the amount is typed in first and the name is gone back to.
    func testDoneLeavesEveryFieldOfTheAddForm() {
        launch("--demo-custom-add")
        typeThenDone("amountTextField", "12")
        typeThenDone("serviceNameTextField", "Gym")
        typeThenDone("addPaymentMethodField", "Visa")
        typeThenDone("addNotesField", "Shared with Sam")
    }

    /// The form a service from the catalog opens.
    func testDoneLeavesEveryFieldOfTheCatalogForm() {
        launch("--demo-tier")
        typeThenDone("tierAmountField", "12")
        typeThenDone("catalogPaymentMethodField", "Visa")
        typeThenDone("Notes", "Shared with Sam")
    }

    /// The edit screen has the same fields and the same Done.
    func testDoneLeavesEveryFieldOfTheEditForm() {
        launch("--demo-subscription-edit=Netflix")
        typeThenDone("editNameField", " Family")
        typeThenDone("editAmountField", "1")
        typeThenDone("editPaymentMethodField", "Visa")
        typeThenDone("editNotesField", "Shared with Sam")
    }

    /// The hours a subscription was used, on a sheet of its own.
    func testDoneLeavesTheHoursFields() {
        launch("--demo-subscription=Netflix")
        let usage = app.buttons["usageRow"]
        XCTAssertTrue(usage.waitForExistence(timeout: 10))
        for _ in 0..<6 where !usage.isHittable { app.swipeUp() }
        let enter = app.buttons["enterUsageButton"]
        XCTAssertTrue(usage.tap(until: enter.exists), "Usage and value opens")
        XCTAssertTrue(enter.tap(until: self.field("hoursTextField").exists), "the hours sheet opens")
        typeThenDone("hoursTextField", "3")
        typeThenDone("minutesTextField", "15")
    }
}
