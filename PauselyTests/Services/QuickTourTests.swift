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
        XCTAssertEqual(pages.map(\.tab), [0, 0, 1, 2, 3], "the walkthrough walks across all four tabs in order")
        XCTAssertEqual(pages.map(\.target), QuickTour.Target.allCases, "each step spotlights its own real control")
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

    func testSpotlightGeometryAndCalloutPlacement() {
        let safe = CGRect(x: 0, y: 60, width: 400, height: 760)
        // A top control gets padded and places the callout below it.
        let topTarget = CGRect(x: 20, y: 80, width: 360, height: 90)
        let topSpot = QuickTour.paddedSpotlight(topTarget, inset: 10, clampedTo: safe)
        XCTAssertEqual(topSpot, CGRect(x: 10, y: 70, width: 380, height: 110))
        XCTAssertEqual(QuickTour.placement(for: topSpot, in: safe, cardHeight: 240, largeText: false), .below)

        // A bottom control flips the callout above it.
        let bottomTarget = CGRect(x: 20, y: 680, width: 360, height: 90)
        let bottomSpot = QuickTour.paddedSpotlight(bottomTarget, inset: 10, clampedTo: safe)
        XCTAssertEqual(QuickTour.placement(for: bottomSpot, in: safe, cardHeight: 240, largeText: false), .above)

        // Accessibility text sizes always use a centred scrollable card so large type never clips.
        XCTAssertEqual(QuickTour.placement(for: topSpot, in: safe, cardHeight: 240, largeText: true), .centered)
        XCTAssertEqual(QuickTour.placement(for: nil, in: safe, cardHeight: 240, largeText: false), .centered)

        // A target overflowing the edges clamps cleanly inside the safe area.
        let edgeTarget = CGRect(x: 0, y: 50, width: 400, height: 60)
        let clamped = QuickTour.paddedSpotlight(edgeTarget, inset: 10, clampedTo: safe)
        XCTAssertEqual(clamped.minX, 8)
        XCTAssertEqual(clamped.maxX, 392)
        XCTAssertEqual(clamped.minY, 64)

        // The pointer caret aims at the target centre and stays inside the card's corners.
        let card = CGRect(x: 20, y: 200, width: 360, height: 220)
        XCTAssertEqual(QuickTour.caretOffsetX(targetCenterX: 200, cardRect: card), 180)
        XCTAssertEqual(QuickTour.caretOffsetX(targetCenterX: 0, cardRect: card), 28)
        XCTAssertEqual(QuickTour.caretOffsetX(targetCenterX: 500, cardRect: card), 332)
    }

    @MainActor
    func testWalkthroughControllerTracksTabsSpotlightAndReturnTab() {
        let controller = QuickTourController()
        XCTAssertFalse(controller.isActive)
        XCTAssertNil(controller.activeTab)

        let homeRect = CGRect(x: 20, y: 80, width: 350, height: 100)
        let importRect = CGRect(x: 20, y: 210, width: 350, height: 90)
        controller.report(target: .homeTotal, globalRect: homeRect)
        controller.report(target: .screenshotImport, globalRect: importRect)
        XCTAssertNil(controller.activeSpotlightGlobalRect, "inactive tour does not publish rects")

        controller.start(returningTo: 3)
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(controller.activeTab, 0)
        XCTAssertEqual(controller.activeTarget, .homeTotal)
        XCTAssertEqual(controller.activeSpotlightGlobalRect, homeRect)

        controller.move(by: 1)
        XCTAssertEqual(controller.activeTab, 0)
        XCTAssertEqual(controller.activeTarget, .screenshotImport)
        XCTAssertEqual(controller.activeSpotlightGlobalRect, importRect)

        controller.move(by: 1)
        XCTAssertEqual(controller.activeTab, 1)
        XCTAssertEqual(controller.activeTarget, .subscriptionsList)
        XCTAssertNil(controller.activeSpotlightGlobalRect, "unmeasured tab waits for its geometry")

        let subsRect = CGRect(x: 20, y: 310, width: 350, height: 70)
        controller.report(target: .subscriptionsList, globalRect: subsRect)
        XCTAssertEqual(controller.activeSpotlightGlobalRect, subsRect)

        controller.move(by: -1)
        XCTAssertEqual(controller.activeTarget, .screenshotImport)
        XCTAssertEqual(controller.activeSpotlightGlobalRect, importRect)

        let restored = controller.finish()
        XCTAssertEqual(restored, 3, "finishing restores the tab where the person opened the walkthrough")
        XCTAssertFalse(controller.isActive)
        XCTAssertNil(controller.activeSpotlightGlobalRect)
    }

    /// Every word of the tour and the card is in the catalog in all six other languages.
    func testEveryTourWordIsTranslated() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Pausely/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        // The test host runs in English, so each page's words are its catalog keys.
        let keys = ["Skip", "Back", "Quick tour", "Get started", "Continue", "Step %lld: %@",
                    "Home", "Subscriptions", "Insights", "Profile",
                    "Take a screenshot of Apple's Subscriptions page. You check what is found before anything is added."]
            + QuickTour.pages.flatMap { [$0.title, $0.body] }
        for key in keys {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], "\"\(key)\" is not in the catalog")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], "\"\(key)\" has no translations")
            XCTAssertEqual(Set(localizations.keys), ["ar", "de", "es", "fr", "ja", "ko"], "\"\(key)\"")
        }
    }
}
