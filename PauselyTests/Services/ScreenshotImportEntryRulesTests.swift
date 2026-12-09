import XCTest
@testable import Pausely

/// Screenshot import is in reach wherever the list is (the owner, 2026-12-07: "make screenshot import more
/// prominent"). Until then it was offered only while the list was empty, behind +, and in Profile. Read from
/// the screens' source, as `ScreenRulesTests` reads it; `ScreenshotImportEntryUITests` taps each one.
final class ScreenshotImportEntryRulesTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        let url = root.appendingPathComponent(path)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "Sources aren't readable from this test run")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Where `marker` is in `text`, or a failure naming it.
    private func place(of marker: String, in text: String, _ file: String) throws -> String.Index {
        try XCTUnwrap(text.range(of: marker)?.lowerBound, "\(file) no longer has \(marker)")
    }

    /// The offer (`ScreenshotImportOffer`: a card until something was added from a screenshot, the owner,
    /// 2026-12-08: "even more prominent"; then one line), on each screen with a list, where adding already is.
    func testScreenshotImportIsInReachWhereverTheListIs() throws {
        // Home: under the total and its +, before what needs a decision; the empty Home has its own pair.
        let home = try source("Pausely/Views/DashboardView.swift")
        let empty = try place(of: "HomeEmpty(", in: home, "Home")
        let homeEntry = try place(of: #"ScreenshotImportOffer(id: "homeImportScreenshotsButton")"#, in: home, "Home")
        let attention = try place(of: "attention.padding(", in: home, "Home")
        XCTAssertTrue(empty < homeEntry && homeEntry < attention, "Home's entry is in the list's branch, above the first decision")

        // Subscriptions: the head of the list, above its search field.
        let list = try source("Pausely/Views/SubscriptionsView.swift")
        let rows = try place(of: "private var list: some View {", in: list, "Subscriptions")
        let listEntry = try place(of: #"ScreenshotImportOffer(id: "listImportScreenshotsButton")"#, in: list, "Subscriptions")
        let search = try place(of: "SearchField(text: $searchText", in: list, "Subscriptions")
        XCTAssertTrue(rows < listEntry && listEntry < search, "the list's entry heads the list")

        // The + page: the first offer, above the search and whatever it finds, and only once.
        let browser = try source("Pausely/Views/SubscriptionBrowserView.swift")
        let top = try place(of: "private var top: some View {", in: browser, "the + page")
        let browserEntry = try place(of: #"ScreenshotImportOffer(id: "browserScreenshotImport")"#, in: browser, "the + page")
        let searchField = try place(of: "\n                searchBar\n", in: browser, "the + page")
        XCTAssertTrue(top < browserEntry && browserEntry < searchField, "screenshot import comes before the search")
        XCTAssertEqual(browser.components(separatedBy: ".screenshotImport }").count - 1, 1, "one screenshot offer on the + page")
    }

    /// One name for the thing: the row says what the import's own page is called, in every place.
    func testTheEntryUsesTheImportsOwnName() throws {
        let row = try source("Pausely/Views/Components/ImportChoices.swift")
        let guide = try source("Pausely/Views/Import/ScreenshotGuide.swift")
        XCTAssertTrue(row.contains(#"title: L10n.string("Import from screenshots")"#))
        let card = try source("Pausely/Views/Components/ScreenshotImportCard.swift")
        XCTAssertTrue(card.contains(#"Text(verbatim: L10n.string("Import from screenshots"))"#), "the card has the same name")
        XCTAssertTrue(card.contains("ImportChoices(onScreenshots: action, onEmail: nil, screenshotsID: id, compact: true)"),
                      "once used, the card steps back to the one-line row")
        XCTAssertTrue(guide.contains(#"Text("Import from screenshots")"#), "the import's first screen has the same name")
    }
}
