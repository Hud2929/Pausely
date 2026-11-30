import XCTest

/// The screenshot importer's real path in the real app: Home's own button, the system's photo picker, the picture's
/// bytes, Vision, the parser, the review, the list. Run by `scripts/statement_import_proof.sh`, which draws the bank
/// feed and the statement table from the test corpus and puts the one under test in the simulator's photo library as
/// its newest photo. Skipped unless that script sets `PAUSELY_STATEMENT_PROOF` (`feed` or `statement`).
@MainActor
final class StatementImportLiveTests: XCTestCase {

    private var which: String { ProcessInfo.processInfo.environment["PAUSELY_STATEMENT_PROOF"] ?? "" }

    override func setUpWithError() throws {
        try XCTSkipIf(which.isEmpty, "Run by scripts/statement_import_proof.sh")
        continueAfterFailure = false
    }

    /// An empty list, the reader's money in US dollars (so the amounts are as drawn), signed in as the demo is.
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--empty-demo-data", "--demo-tab=0", "--demo-currency=USD",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-debug_free_pro", "NO", "-debug_premium_override", "NO"]
        app.launch()
        return app
    }

    /// From Home to the review: the app's own import button, then the newest photo in the system's picker.
    private func importNewestPhoto(_ app: XCUIApplication) {
        let homeImport = app.buttons["homeImportScreenshotsButton"]
        XCTAssertTrue(homeImport.waitForExistence(timeout: 15), "Home offers the import")
        let choose = app.buttons["chooseScreenshotsButton"]
        XCTAssertTrue(homeImport.tap(until: choose.exists, within: 10), "the importer opens")
        XCTAssertTrue(choose.tap(until: !choose.isHittable, within: 10), "the photo picker opens")
        sleep(3)
        let photos = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'"))
        if !photos.firstMatch.waitForExistence(timeout: 10) {
            print("LIVEPROOF picker tree:\n\(app.debugDescription)")
            XCTFail("no photo in the picker")
            return
        }
        print("LIVEPROOF photos in the picker: \(photos.allElementsBoundByIndex.map(\.label))")
        // The newest photo: the picker lists the library newest first.
        let newest = photos.element(boundBy: 0)
        print("LIVEPROOF picking: \(newest.label)")
        // The picker is drawn by another process: its photos can be read but not judged hittable, so the tap goes to
        // the photo's middle.
        newest.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let review = app.buttons["confirmScreenshotImportButton"].waitForExistence(timeout: 60)
        // One snapshot of the screen, not one query per element: the screen may still be changing.
        if !review { print("LIVEPROOF instead of the review: \(app.debugDescription.prefix(3000))") }
        XCTAssertTrue(review, "the review appears")
    }

    private func row(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.descendants(matching: .any)["screenshotRow_\(name)"]
    }

    private func anything(_ app: XCUIApplication, containing word: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", word)).firstMatch.exists
    }

    /// Adds what is ticked, then finds each name on the list with its price.
    private func addAndFind(_ app: XCUIApplication, _ expected: [(String, String)]) {
        let confirm = app.buttons["confirmScreenshotImportButton"]
        print("LIVEPROOF button: \(confirm.label)")
        let done = app.buttons["screenshotDoneButton"]
        XCTAssertTrue(confirm.tap(until: done.exists, within: 10))
        print("LIVEPROOF outcome: \(app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))")
        XCTAssertTrue(done.tap(until: !done.exists, within: 10))
        let list = app.tabBars.buttons.element(boundBy: 1)
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        list.tap()
        sleep(2)
        for (name, price) in expected {
            let named = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, price))
            XCTAssertTrue(named.firstMatch.waitForExistence(timeout: 10), "\(name) at \(price) on the list")
            print("LIVEPROOF on the list: \(named.firstMatch.label)")
        }
    }

    /// The bank feed (C1): two subscriptions ticked, the coffees offered under "Other charges", no salary or balance.
    func testTheBankFeedReachesTheList() throws {
        try XCTSkipUnless(which == "feed")
        let app = launch()
        importNewestPhoto(app)
        XCTAssertTrue(app.staticTexts["Found 2 subscriptions"].waitForExistence(timeout: 5))
        for (name, price) in [("Netflix", "$15.49"), ("Spotify", "$11.99")] {
            XCTAssertTrue(row(app, name).label.contains(price), row(app, name).label)
            XCTAssertTrue(row(app, name).isSelected, "\(name) is ticked")
            print("LIVEPROOF review row: \(row(app, name).label)")
        }
        // The other charges start closed under one line (since 2026-11-29, `otherChargesToggle`): opened, the
        // coffees are there, unticked.
        let others = app.buttons["otherChargesToggle"]
        XCTAssertTrue(others.waitForExistence(timeout: 5), "the other charges are offered")
        XCTAssertTrue(others.tap(until: app.staticTexts["Other charges"].exists), "and open in place")
        let coffee = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'screenshotRow_Starbucks'")).firstMatch
        XCTAssertTrue(coffee.exists)
        XCTAssertFalse(coffee.isSelected, "a coffee is not ticked")
        print("LIVEPROOF review row: \(coffee.label)")
        for word in ["Payroll", "Balance", "Checking", "2,340.11", "1,850.00"] { XCTAssertFalse(anything(app, containing: word), word) }
        XCTAssertEqual(app.buttons["confirmScreenshotImportButton"].label, "Add 2 to my list")
        addAndFind(app, [("Netflix", "15.49"), ("Spotify", "11.99")])
    }

    /// The statement table (C2): three subscriptions and nothing else, no deposit and no balance.
    func testTheStatementTableReachesTheList() throws {
        try XCTSkipUnless(which == "statement")
        let app = launch()
        importNewestPhoto(app)
        XCTAssertTrue(app.staticTexts["Found 3 subscriptions"].waitForExistence(timeout: 5))
        for (name, price) in [("Netflix", "$16.49"), ("Spotify", "$11.99"), ("Planet Fitness", "$24.99")] {
            XCTAssertTrue(row(app, name).label.contains(price), row(app, name).label)
            XCTAssertTrue(row(app, name).isSelected, "\(name) is ticked")
            print("LIVEPROOF review row: \(row(app, name).label)")
        }
        XCTAssertFalse(app.staticTexts["Other charges"].exists, "nothing else on the statement")
        for word in ["ACME", "INTERAC", "1,850.00", "2,325.06", "4,163.07"] { XCTAssertFalse(anything(app, containing: word), word) }
        XCTAssertEqual(app.buttons["confirmScreenshotImportButton"].label, "Add 3 to my list")
        addAndFind(app, [("Netflix", "16.49"), ("Spotify", "11.99"), ("Planet Fitness", "24.99")])
    }
}
