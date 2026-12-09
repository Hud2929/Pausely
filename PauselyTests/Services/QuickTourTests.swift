import XCTest
@testable import Pausely

/// The quick tour for someone new (the owner, 2026-12-08: "a little quick tutorial on the app for all new users
/// explaining everything briefly and which is very easy to read") and the screenshot card that steps back to a
/// row once it has been used.
final class QuickTourTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "QuickTourTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    func testTheTourIsFiveShortPagesInOrder() {
        let pages = QuickTour.pages
        XCTAssertEqual(pages.map(\.id), [0, 1, 2, 3, 4])
        XCTAssertEqual(pages.map(\.symbol), ["house", "photo.on.rectangle.angled", "bell", "chart.bar", "person"])
        for page in pages {
            XCTAssertLessThanOrEqual(page.title.split(separator: " ").count, 6, "\"\(page.title)\" is a title of a few words")
            XCTAssertLessThanOrEqual(page.body.split(separator: " ").count, 20, "\"\(page.body)\" is a sentence or two, not a paragraph")
            let sentences = page.body.split(separator: ".").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            XCTAssertLessThanOrEqual(sentences.count, 2, "\"\(page.body)\" is at most two sentences")
        }
    }

    /// The tour names the places the app shows, so the person can find each one after it.
    func testTheTourNamesTheTabsAndTheReceiptAsTheAppDoes() {
        let pages = QuickTour.pages
        XCTAssertTrue(pages[0].title.contains("Home"))
        XCTAssertTrue(pages[1].body.contains("Apple's Subscriptions page"))
        XCTAssertTrue(pages[3].body.contains("Insights") && pages[3].body.contains("Savings Receipt"))
        XCTAssertTrue(pages[4].body.hasPrefix("In Profile"))
    }

    func testTheTourWaitsUntilTheFirstRunEndsAndShowsOnce() {
        XCTAssertFalse(defaults.bool(forKey: QuickTour.pendingKey), "someone updating never went through the first run here")
        QuickTour.arm(defaults)
        XCTAssertTrue(defaults.bool(forKey: QuickTour.pendingKey))
        QuickTour.markShown(defaults)
        XCTAssertFalse(defaults.bool(forKey: QuickTour.pendingKey), "once shown, it does not come back by itself")
    }

    func testTheTourNeverOpensOverATestADemoOrAnotherSheet() {
        XCTAssertTrue(QuickTour.presents(pending: true, automated: false, anotherSheetIsUp: false))
        XCTAssertFalse(QuickTour.presents(pending: false, automated: false, anotherSheetIsUp: false))
        XCTAssertFalse(QuickTour.presents(pending: true, automated: true, anotherSheetIsUp: false))
        XCTAssertFalse(QuickTour.presents(pending: true, automated: false, anotherSheetIsUp: true))
    }

    func testTheScreenshotCardStepsBackOnlyAfterSomethingWasAdded() {
        ScreenshotImportOffer.recordUse(added: 0, defaults)
        XCTAssertNil(defaults.object(forKey: ScreenshotImportOffer.usedKey), "an import that added nothing keeps the card")
        ScreenshotImportOffer.recordUse(added: 3, defaults)
        XCTAssertEqual(defaults.object(forKey: ScreenshotImportOffer.usedKey) as? Bool, true)
    }

    /// Every word of the tour and the card is in the catalog in all six other languages.
    func testEveryTourWordIsTranslated() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Pausely/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        // The test host runs in English, so each page's words are its catalog keys.
        let keys = ["Skip", "Quick tour", "Get started", "Continue",
                    "Take a screenshot of Apple's Subscriptions page. You check what is found before anything is added."]
            + QuickTour.pages.flatMap { [$0.title, $0.body] }
        for key in keys {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], "\"\(key)\" is not in the catalog")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], "\"\(key)\" has no translations")
            XCTAssertEqual(Set(localizations.keys), ["ar", "de", "es", "fr", "ja", "ko"], "\"\(key)\"")
        }
    }
}
