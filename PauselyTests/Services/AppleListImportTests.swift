import UIKit
import XCTest
@testable import Pausely

/// Apple's list of subscriptions (Settings › your name › Subscriptions), read from a screenshot into the review and onto
/// the first run's slip (2026-12-06). No real screenshot of that page was available when these were written: the two
/// layouts are drawn from what Apple documents (a row's name, its plan, "Renews …" or "Expired …", sections for active
/// and inactive) and both plausible ways the price may or may not show. Each is read as drawn (one box per run) and
/// live (drawn to a picture and read by Vision).
final class AppleListImportTests: XCTestCase {

    typealias Item = ScreenshotParser.DetectedItem

    let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }()

    func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    var now: Date { day(2026, 11, 23) }

    // MARK: - The two layouts

    /// One row as Apple draws it: the name, the plan under it, the renewal or expiry under that; a price, when shown,
    /// at the end of the name's line.
    static func row(_ name: String, _ plan: String, _ when: String, price: String? = nil, y: CGFloat) -> [StatementInk] {
        [StatementInk(name, x: 190, y: y, size: 36, bold: true),
         StatementInk(plan, x: 190, y: y + 50, size: 28, muted: true),
         StatementInk(when, x: 190, y: y + 92, size: 28, muted: true)]
            + (price.map { [StatementInk($0, x: 60, y: y, size: 34, right: true)] } ?? [])
    }

    /// Layout A: no price on any row. Dark, US dates, a name the catalog does not know, an expired row.
    static let withoutPrices = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Apple Account", x: 90, y: 120, size: 32),
        StatementInk("Subscriptions", y: 200, size: 60, bold: true),
        StatementInk("ACTIVE", y: 330, size: 26, muted: true),
    ] + row("Apple Music", "Individual", "Renews December 19, 2026", y: 390)
      + row("YouTube Premium", "Individual (Monthly)", "Renews December 3, 2026", y: 590)
      + row("iCloud+", "200 GB", "Renews December 1, 2026", y: 790)
      + row("Sleepwell Sounds", "Premium (Monthly)", "Renews December 9, 2026", y: 990) + [
        StatementInk("INACTIVE", y: 1220, size: 26, muted: true),
    ] + row("Max", "Ad-Free (Monthly)", "Expired November 3, 2026", y: 1280) + [
        StatementInk("Share New Subscriptions", y: 1560, size: 34),
        StatementInk("Renewal Receipts", y: 1680, size: 34),
    ])

    /// Layout B: a price at the end of each row's name line. Light, day-first dates.
    static let withPrices = StatementShot(dark: false, inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Subscriptions", y: 200, size: 60, bold: true),
        StatementInk("ACTIVE", y: 330, size: 26, muted: true),
    ] + row("Apple Music", "Individual (Monthly)", "Renews 19 December 2026", price: "$10.99", y: 390)
      + row("YouTube Premium", "Individual (Monthly)", "Renews 3 December 2026", price: "$13.99", y: 590)
      + row("iCloud+", "200 GB (Monthly)", "Renews 1 December 2026", price: "$2.99", y: 790) + [
        StatementInk("INACTIVE", y: 1020, size: 26, muted: true),
    ] + row("Max", "Ad-Free (Monthly)", "Expired 3 November 2026", price: "$16.99", y: 1080))

    func parse(_ shot: StatementShot, label: String) -> [Item] {
        let items = ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: "USD", now: now, calendar: calendar)
        print("APPLE LIST \(label) parser: \(StatementCorpus.describe(items, calendar: calendar))")
        return items
    }

    func scan(_ shot: StatementShot, label: String) async throws -> [Item] {
        let observations = try await ScreenshotOCR.recognizeText(in: try XCTUnwrap(shot.picture().pngData()))
        let items = ScreenshotParser.parse(pages: [observations], defaultCurrency: "USD", now: now, calendar: calendar)
        print("APPLE LIST \(label) live vision: \(observations.map(\.text))")
        print("APPLE LIST \(label) live: \(StatementCorpus.describe(items, calendar: calendar))")
        return items
    }

    func named(_ items: [Item], _ name: String) -> Item? { items.first { $0.name == name } }

    /// Every active row is kept with its renewal and Apple as what bills it, with no price; the expired one is listed,
    /// never ticked; nothing on the page around the rows is a row.
    func checkWithoutPrices(_ items: [Item], file: StaticString = #filePath, line: UInt = #line) {
        let described = StatementCorpus.describe(items, calendar: calendar)
        XCTAssertEqual(Set(items.map(\.name)), ["Apple Music", "YouTube Premium", "iCloud+", "Sleepwell Sounds", "Max"],
                       described, file: file, line: line)
        for (name, renews) in [("Apple Music", day(2026, 12, 19)), ("YouTube Premium", day(2026, 12, 3)),
                               ("iCloud+", day(2026, 12, 1)), ("Sleepwell Sounds", day(2026, 12, 9))] {
            let item = named(items, name)
            XCTAssertNil(item?.amount, "\(name) shows no price: \(described)", file: file, line: line)
            XCTAssertEqual(item?.renewalDate, renews, "\(name)'s renewal: \(described)", file: file, line: line)
            XCTAssertEqual(item?.paymentMethod, "Apple", file: file, line: line)
            XCTAssertEqual(item?.isCancelled, false, file: file, line: line)
            XCTAssertNil(item?.doubt, "a row of Apple's list is a subscription: \(described)", file: file, line: line)
        }
        XCTAssertEqual(named(items, "Max")?.isCancelled, true, "under Inactive: \(described)", file: file, line: line)
        XCTAssertEqual(named(items, "Sleepwell Sounds")?.knownService, false, file: file, line: line)
        for item in items {
            XCTAssertFalse(ScreenshotImportSupport.startsTicked(item, existing: nil, keptForLater: false),
                           "\(item.name) has no price yet, so it is not ticked", file: file, line: line)
        }
    }

    /// Every price is read and is the row's own; the expired row is listed, never ticked.
    func checkWithPrices(_ items: [Item], file: StaticString = #filePath, line: UInt = #line) {
        let described = StatementCorpus.describe(items, calendar: calendar)
        for (name, price, renews) in [("Apple Music", "10.99", day(2026, 12, 19)), ("YouTube Premium", "13.99", day(2026, 12, 3)),
                                      ("iCloud+", "2.99", day(2026, 12, 1))] {
            let item = named(items, name)
            XCTAssertEqual(item?.amount, Decimal(string: price), "\(name): \(described)", file: file, line: line)
            XCTAssertEqual(item?.renewalDate, renews, "\(name)'s renewal: \(described)", file: file, line: line)
            XCTAssertEqual(item?.paymentMethod, "Apple", file: file, line: line)
            XCTAssertNil(item?.usualPriceSite, file: file, line: line)
            XCTAssertTrue(item.map { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) } ?? false,
                          "\(name) starts ticked: \(described)", file: file, line: line)
        }
        let max = named(items, "Max")
        XCTAssertEqual(max?.isCancelled, true, described, file: file, line: line)
        XCTAssertFalse(max.map { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) } ?? true,
                       file: file, line: line)
        XCTAssertEqual(items.count, 4, described, file: file, line: line)
    }

    func testAppleListWithoutPrices() { checkWithoutPrices(parse(Self.withoutPrices, label: "A")) }
    func testLiveAppleListWithoutPrices() async throws { checkWithoutPrices(try await scan(Self.withoutPrices, label: "A")) }
    func testAppleListWithPrices() { checkWithPrices(parse(Self.withPrices, label: "B")) }
    func testLiveAppleListWithPrices() async throws { checkWithPrices(try await scan(Self.withPrices, label: "B")) }

    // MARK: - A row without its price

    /// A price book of four services, read for the US on 6 December 2026.
    static let book = PriceBook(services: [
        service("Apple Music", standard: "Individual", [("Individual", "10.99", .month)]),
        service("iCloud+", standard: nil, [("50 GB", "0.99", .month), ("200 GB", "2.99", .month), ("2 TB", "9.99", .month)]),
        service("Headspace", standard: "Annual", [("Annual", "69.99", .year)]),
        service("Duolingo", standard: nil, [("Super (monthly)", "12.99", .month), ("Super (annual)", "59.99", .year)]),
    ])

    static func service(_ name: String, standard: String?, _ plans: [(String, String, PriceBook.Period)]) -> PriceBook.Service {
        PriceBook.Service(id: name.lowercased(), names: [name], markets: [
            PriceBook.Market(country: "US", currency: "USD", source: "https://www.\(name.lowercased().filter(\.isLetter)).com/plans",
                             checked: "2026-12-06", standard: standard,
                             plans: plans.map { PriceBook.Plan(name: $0.0, price: Decimal(string: $0.1)!, period: $0.2) }),
        ])
    }

    func usual(_ items: [Item]) -> [Item] {
        ScreenshotImportSupport.withUsualPrices(items, region: "US", rates: .fallback, now: day(2026, 12, 10), book: Self.book)
    }

    /// A row Apple shows without a price gets the usual one when the book has exactly one; with several plans and none
    /// marked usual it waits for the person; an expired row and a name the book does not hold are left as they are.
    func testARowWithoutAPriceGetsTheUsualOneOnlyWhenThereIsExactlyOne() {
        let items = usual(parse(Self.withoutPrices, label: "A usual"))
        let music = named(items, "Apple Music")
        XCTAssertEqual(music?.amount, Decimal(string: "10.99"))
        XCTAssertEqual(music?.usualPriceSite, "applemusic.com")
        XCTAssertEqual(music?.frequency, .monthly)
        XCTAssertTrue(music.map { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) } ?? false,
                      "a known service on Apple's list, with its usual price, starts ticked")
        XCTAssertNil(named(items, "iCloud+")?.amount, "three plans and none usual: the person picks")
        XCTAssertNil(named(items, "iCloud+")?.usualPriceSite)
        XCTAssertNil(named(items, "YouTube Premium")?.amount, "not in the book")
        XCTAssertNil(named(items, "Max")?.amount, "expired: left as it is")

        // A row whose price the screenshot showed keeps it, and a bank's row is never given one.
        let read = usual(parse(Self.withPrices, label: "B usual"))
        XCTAssertEqual(named(read, "Apple Music")?.amount, Decimal(string: "10.99"))
        XCTAssertNil(named(read, "Apple Music")?.usualPriceSite)
        var bankRow = Item(id: "apple music", name: "Apple Music", category: "Music", amount: nil, currency: "USD",
                           frequency: .monthly, renewalDate: nil, trialEndsAt: nil, isCancelled: false)
        bankRow.knownService = true
        XCTAssertNil(usual([bankRow]).first?.amount, "only Apple's rows")
    }

    /// At the row's period: a period read from the screen takes the one plan at that period; an assumed monthly never
    /// takes a yearly price.
    func testAUsualPriceIsAlwaysAtTheRowsOwnPeriod() {
        func appleRow(_ name: String, _ frequency: BillingFrequency, assumed: Bool) -> Item {
            Item(id: name.lowercased(), name: name, category: "Other", amount: nil, currency: "USD", frequency: frequency,
                 renewalDate: nil, trialEndsAt: nil, isCancelled: false, paymentMethod: "Apple", periodAssumed: assumed)
        }
        let rows = usual([appleRow("Headspace", .monthly, assumed: true), appleRow("Duolingo", .yearly, assumed: false),
                          appleRow("Duolingo", .monthly, assumed: true)])
        XCTAssertNil(rows[0].amount, "the usual plan is yearly; the row's period is only assumed monthly")
        XCTAssertEqual(rows[1].amount, Decimal(string: "59.99"), "the one yearly plan, for a row read as yearly")
        XCTAssertNil(rows[2].amount, "no usual plan, and a period only assumed")
    }

    /// A later screenshot that shows the price replaces the usual one; a scan that adds nothing changes nothing.
    func testAPriceReadLaterReplacesTheUsualOne() {
        let first = ScreenshotImportSupport.merged(parse(Self.withoutPrices, label: "A merge"), into: [], currency: "USD",
                                                   region: "US", rates: .fallback, now: day(2026, 12, 10), book: Self.book)
        XCTAssertEqual(named(first.rows, "Apple Music")?.usualPriceSite, "applemusic.com")
        XCTAssertTrue(first.added.contains("apple music"))
        let again = ScreenshotImportSupport.merged(parse(Self.withoutPrices, label: "A again"), into: first.rows, currency: "USD",
                                                   region: "US", rates: .fallback, now: day(2026, 12, 10), book: Self.book)
        XCTAssertTrue(ScreenshotImportSupport.addsNothing(before: first.rows, after: again.rows), "the same screenshot again")
        let priced = ScreenshotImportSupport.merged(parse(Self.withPrices, label: "B merge"), into: first.rows, currency: "USD",
                                                    region: "US", rates: .fallback, now: day(2026, 12, 10), book: Self.book)
        XCTAssertEqual(named(priced.rows, "Apple Music")?.amount, Decimal(string: "10.99"))
        XCTAssertNil(named(priced.rows, "Apple Music")?.usualPriceSite, "the screenshot's own price")
        XCTAssertEqual(named(priced.rows, "iCloud+")?.amount, Decimal(string: "2.99"))
    }

    /// The row says where a usual price comes from, and not "Counted as monthly" (the plan's period is the site's).
    func testAUsualPriceSaysWhereItIsFrom() {
        let music = named(usual(parse(Self.withoutPrices, label: "A detail")), "Apple Music")!
        let detail = ScreenshotImportSupport.detailLine(for: music, existing: nil, fillsDate: false, updatesPrice: false,
                                                        keptForLater: false) ?? ""
        XCTAssertTrue(detail.contains("Usual price on applemusic.com"), detail)
        XCTAssertFalse(detail.contains("Counted as monthly"), detail)
        // Without its day (the line depends on today's date), a row with no price yet says nothing: not "Counted as monthly".
        var cloud = named(usual(parse(Self.withoutPrices, label: "A detail")), "iCloud+")!
        cloud.renewalDate = nil
        XCTAssertTrue(cloud.periodAssumed)
        XCTAssertNil(ScreenshotImportSupport.detailLine(for: cloud, existing: nil, fillsDate: false, updatesPrice: false,
                                                        keptForLater: false), "no price yet: nothing is counted as monthly")
        XCTAssertEqual(music.tallyLine()?.isConfirmed, false, "a usual price is not the person's own")
        XCTAssertEqual(named(parse(Self.withPrices, label: "B line"), "Apple Music")?.tallyLine()?.isConfirmed, true)
    }

    // MARK: - The row editor's plans

    func testTheEditorOffersThePlansOnlyWhereTheScreenshotShowedNoPrice() {
        let rows = usual(parse(Self.withoutPrices, label: "A editor"))
        let at = day(2026, 12, 10)
        let cloud = ScreenshotRowEdit(named(rows, "iCloud+")!, now: at, calendar: calendar)
        XCTAssertEqual(cloud.planChoices(region: "US", rates: .fallback, now: at, book: Self.book)?.choices.map(\.plan),
                       ["50 GB", "200 GB", "2 TB"])
        let music = ScreenshotRowEdit(named(rows, "Apple Music")!, now: at, calendar: calendar)
        XCTAssertNotNil(music.planChoices(region: "US", rates: .fallback, now: at, book: Self.book), "a usual price can be changed")
        let read = ScreenshotRowEdit(named(parse(Self.withPrices, label: "B editor"), "Apple Music")!, now: at, calendar: calendar)
        XCTAssertNil(read.planChoices(region: "US", rates: .fallback, now: at, book: Self.book), "the screenshot's price is not second-guessed")
    }

    func testAPlanPickedIsThePersonsPriceAndCycle() throws {
        let rows = usual(parse(Self.withoutPrices, label: "A pick"))
        let at = day(2026, 12, 10)
        let catalog = ScreenshotParser.serviceCatalog()

        let cloud = try XCTUnwrap(named(rows, "iCloud+"))
        var edit = ScreenshotRowEdit(cloud, now: at, calendar: calendar)
        let plans = try XCTUnwrap(edit.planChoices(region: "US", rates: .fallback, now: at, book: Self.book))
        edit.pick(plans.choices[1], locale: Locale(identifier: "en_US"))
        let picked = edit.applied(to: cloud, among: rows, catalog: catalog, now: at, calendar: calendar)
        XCTAssertEqual(picked.amount, Decimal(string: "2.99"))
        XCTAssertEqual(picked.frequency, .monthly)
        XCTAssertNil(picked.usualPriceSite)
        XCTAssertEqual(picked.tallyLine()?.isConfirmed, true)

        // Tapping the usual plan itself confirms it; saving without touching the price leaves it usual.
        let music = try XCTUnwrap(named(rows, "Apple Music"))
        var confirm = ScreenshotRowEdit(music, now: at, calendar: calendar)
        let usualPlan = try XCTUnwrap(confirm.planChoices(region: "US", rates: .fallback, now: at, book: Self.book)?.prefill)
        confirm.pick(usualPlan, locale: Locale(identifier: "en_US"))
        XCTAssertNil(confirm.applied(to: music, among: rows, catalog: catalog, now: at, calendar: calendar).usualPriceSite)
        let untouched = ScreenshotRowEdit(music, now: at, calendar: calendar)
        XCTAssertEqual(untouched.applied(to: music, among: rows, catalog: catalog, now: at, calendar: calendar).usualPriceSite,
                       "applemusic.com")
    }

    // MARK: - Onto the first run's slip

    /// What starts ticked on the review lands on the slip: amount, currency, cycle, renewal, whether the price is the
    /// person's own. The expired row and the rows still without a price do not.
    func testTheTickedRowsLandOnTheSlip() {
        let rows = usual(parse(Self.withoutPrices, label: "A slip"))
        let lines = rows.filter { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) }
            .compactMap { ScreenshotImportSupport.tallyLine(for: $0, existing: nil) }
        var tally = Tally(currency: "USD")
        tally.mergeDetected(lines)
        XCTAssertEqual(tally.lines.map(\.name), ["Apple Music"])
        let line = tally.lines[0]
        XCTAssertEqual(line.amount, Decimal(string: "10.99"))
        XCTAssertEqual(line.currency, "USD")
        XCTAssertEqual(line.frequency, .monthly)
        XCTAssertEqual(line.anchor, day(2026, 12, 19))
        XCTAssertEqual(line.paymentMethod, "Apple")
        XCTAssertFalse(line.isConfirmed)
        XCTAssertTrue(tally.isApproximate, "the total is \"about\" while a usual price is on it")
    }

    /// A price read from a screenshot replaces the slip's typical one and is confirmed; a usual price never replaces one
    /// the person typed; a line with no amount is never put on the slip.
    func testWhatAScreenshotAddsToALineAlreadyOnTheSlip() {
        var tally = Tally(currency: "USD")
        let spotify = TallyService(name: "Spotify", category: .music)
        let music = TallyService(name: "Apple Music", category: .music)
        tally.toggle(spotify, amount: Decimal(string: "12.99"), confirmed: false)
        tally.toggle(music, amount: Decimal(string: "5.99"), confirmed: true)
        tally.mergeDetected([
            TallyLine(name: "Spotify", category: "Music", amount: Decimal(string: "11.99")!, currency: "USD", isConfirmed: true,
                      frequency: .monthly, anchor: day(2026, 12, 2), notifyBeforeDays: 3),
            TallyLine(name: "Apple Music", category: "Music", amount: Decimal(string: "10.99")!, currency: "USD", isConfirmed: false,
                      frequency: .monthly, anchor: day(2026, 12, 19), paymentMethod: "Apple", notifyBeforeDays: 3),
            TallyLine(name: "Nothing", category: "Other", amount: 0, currency: "USD", notifyBeforeDays: 3),
        ])
        XCTAssertEqual(tally.lines.map(\.name), ["Spotify", "Apple Music"])
        XCTAssertEqual(tally.lines[0].amount, Decimal(string: "11.99"))
        XCTAssertTrue(tally.lines[0].isConfirmed)
        XCTAssertEqual(tally.lines[0].anchor, day(2026, 12, 2))
        XCTAssertEqual(tally.lines[1].amount, Decimal(string: "5.99"), "the person's own price stays")
        XCTAssertTrue(tally.lines[1].isConfirmed)
        XCTAssertEqual(tally.lines[1].anchor, day(2026, 12, 19), "the renewal is added")
        XCTAssertEqual(tally.lines[1].paymentMethod, "Apple")
        XCTAssertFalse(tally.isApproximate)
    }

    // MARK: - The guide picks up on return

    func testThePickerOpensByItselfOnceOnTheFirstReturnFromTheLink() {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var trip = ScreenshotGuideTrip()
        XCTAssertFalse(trip.stepThreeLeads)

        trip.openedLink(at: start)
        trip.wentAway(at: start.addingTimeInterval(0.5))
        XCTAssertTrue(trip.cameBack(at: start.addingTimeInterval(40)), "back from Apple's list: the picker opens")
        XCTAssertTrue(trip.stepThreeLeads)

        trip.openedLink(at: start.addingTimeInterval(60))
        trip.wentAway(at: start.addingTimeInterval(61))
        XCTAssertFalse(trip.cameBack(at: start.addingTimeInterval(90)), "only once")
        XCTAssertTrue(trip.stepThreeLeads, "step 3 still leads")
    }

    func testAMomentAwayOrNoLinkIsNotATrip() {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var noLink = ScreenshotGuideTrip()
        noLink.wentAway(at: start)
        XCTAssertFalse(noLink.cameBack(at: start.addingTimeInterval(60)), "away without the link")
        XCTAssertFalse(noLink.stepThreeLeads)

        var glance = ScreenshotGuideTrip()
        glance.openedLink(at: start)
        glance.wentAway(at: start.addingTimeInterval(0.2))
        XCTAssertFalse(glance.cameBack(at: start.addingTimeInterval(1.5)), "back before a screenshot could be taken")
        XCTAssertFalse(glance.stepThreeLeads)
        glance.wentAway(at: start.addingTimeInterval(5))
        XCTAssertTrue(glance.cameBack(at: start.addingTimeInterval(5 + ScreenshotGuideTrip.minimumAway)), "the next real trip counts")

        var inactiveOnly = ScreenshotGuideTrip()
        inactiveOnly.openedLink(at: start)
        XCTAssertFalse(inactiveOnly.cameBack(at: start.addingTimeInterval(30)), "never in the background (an alert, Control Center)")

        var failed = ScreenshotGuideTrip()
        failed.openedLink(at: start)
        failed.linkFailed()
        failed.wentAway(at: start.addingTimeInterval(1))
        XCTAssertFalse(failed.cameBack(at: start.addingTimeInterval(60)), "the link did not open")
        XCTAssertFalse(failed.stepThreeLeads)
    }

    // MARK: - The buttons for a screenshot

    func testTheButtonsForAScreenshotOnThisDevice() {
        XCTAssertEqual(ScreenshotKeys.on(hasHomeButton: false, isPad: false), .sideAndVolumeUp)
        XCTAssertEqual(ScreenshotKeys.on(hasHomeButton: true, isPad: false), .sideAndHome)
        XCTAssertEqual(ScreenshotKeys.on(hasHomeButton: false, isPad: true), .topAndVolumeUp)
        XCTAssertEqual(ScreenshotKeys.on(hasHomeButton: true, isPad: true), .topAndHome)
        XCTAssertEqual(ScreenshotKeys.sideAndVolumeUp.instruction, "Press the side button and the volume up button at the same time.")
        XCTAssertEqual(ScreenshotKeys.sideAndHome.instruction, "Press the side button and the Home button at the same time.")
        XCTAssertTrue(ScreenshotKeys.topAndHome.usesHomeButton)
        XCTAssertFalse(ScreenshotKeys.topAndVolumeUp.usesHomeButton)
    }
}
