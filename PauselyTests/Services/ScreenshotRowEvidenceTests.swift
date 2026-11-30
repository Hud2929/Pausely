import CoreGraphics
import XCTest
@testable import Pausely

/// R16 (2026-11-29): the second set of real bank pictures, as rules on made-up screens with invented merchants. A row with no
/// price is no row on a bank's page; a name the catalog does not know is a row only with evidence on the row or its group; a
/// direction, a state, an account, a pot, a category, a button or a titled person is never a merchant's name; money-in words
/// win over a printed minus; "likely" needs a price and a merchant.
final class ScreenshotRowEvidenceTests: XCTestCase {

    private typealias Item = ScreenshotParser.DetectedItem

    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func describe(_ items: [Item]) -> String { StatementCorpus.describe(items, calendar: calendar) }

    private func parse(_ shot: StatementShot, _ currency: String) -> [Item] {
        ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: currency, now: day(2026, 11, 23), calendar: calendar)
    }

    private func row(_ name: String, _ amount: String, y: CGFloat, under: String? = nil, size: CGFloat = 30) -> [StatementInk] {
        [StatementInk(name, x: 130, y: y, size: size, bold: true), StatementInk(amount, y: y, size: size, right: true)]
            + (under.map { [StatementInk($0, x: 130, y: y + size * 1.4, size: size * 0.8, muted: true)] } ?? [])
    }

    private func names(_ items: [Item]) -> [String] { items.map(\.name).sorted() }

    // MARK: - (a) No price, no row; (b) likely needs a price and a merchant

    func testARowWithNoPriceIsNoRowOnABanksPageButMayBeOnAListOfSubscriptions() {
        let bank = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true),
                                              StatementInk("Welcome", x: 130, y: 220, size: 30, bold: true), StatementInk("May 6", x: 130, y: 262, size: 24),
                                              StatementInk("Card - 8441", x: 130, y: 340, size: 30, bold: true), StatementInk("due Jun 19", x: 130, y: 382, size: 24)]
            + row("Corner Bakery", "-$4.20", y: 460)), "USD")
        XCTAssertEqual(names(bank), ["Corner Bakery"], describe(bank))
        // A list of subscriptions may carry a row without its price: its renewal is still worth having.
        let list = parse(StatementShot(inks: [StatementInk("Streamco Plus", x: 130, y: 220, size: 30, bold: true),
                                              StatementInk("Renews Dec 19", x: 130, y: 262, size: 24)]
            + row("Tunesy", "$9.99/month", y: 360)), "USD")
        XCTAssertEqual(names(list), ["Streamco Plus", "Tunesy"], describe(list))
    }

    func testAPlanOrALoansFiguresAreNeverLikely() {
        let items = parse(StatementShot(inks: [StatementInk("You could borrow", y: 140, size: 26), StatementInk("$851,600", y: 180, size: 44, bold: true),
                                               StatementInk("Repayments", x: 130, y: 300, size: 26), StatementInk("Upfront costs", x: 560, y: 300, size: 26),
                                               StatementInk("$5,260", x: 130, y: 340, size: 34, bold: true), StatementInk("$51,828", x: 560, y: 340, size: 34, bold: true),
                                               StatementInk("Monthly repayments", x: 130, y: 390, size: 22)]), "AUD")
        XCTAssertEqual(items, [], describe(items))
    }

    // MARK: - (c) A direction or a state is never a name

    /// A compact list (a small photo of a phone): each row's day and direction under its name, the amount on the name's line.
    func testADirectionLabelIsNeverANameAndEachRowKeepsItsOwnDay() {
        var inks = [StatementInk("Letzte 7 Tage", y: 140, size: 20)]
        for (index, (name, amount, date)) in [("Nordwind Markt", "-27,59 €", "14.11.26 • Ausgang"), ("Kaffeehaus Ost", "-12,99 €", "12.11.26 • Ausgang"),
                                               ("Brotzeit Eck", "-8,00 €", "11.11.26 + Ausgang"), ("Lohn Firma", "+1.899,37 €", "10.11.26 • Eingang")].enumerated() {
            let y = 190 + CGFloat(index) * 40
            inks += [StatementInk(name, x: 130, y: y, size: 16, bold: true), StatementInk(amount, y: y, size: 16, right: true),
                     StatementInk(date, x: 130, y: y + 19, size: 10, muted: true)]
        }
        let items = parse(StatementShot(inks: inks), "EUR")
        XCTAssertEqual(names(items), ["Brotzeit Eck", "Kaffeehaus Ost", "Nordwind Markt"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Kaffeehaus Ost" }?.amount, Decimal(string: "12.99"), describe(items))
        XCTAssertEqual(items.first { $0.name == "Kaffeehaus Ost" }?.renewalDate, day(2026, 11, 12), describe(items))
        XCTAssertEqual(items.first { $0.name == "Brotzeit Eck" }?.renewalDate, day(2026, 11, 11), "a bullet read as +: \(describe(items))")
        for label in ["Ausgang", "Eingang", "Card", "Pending", "Completed", "Upcoming payment", "Débit", "Pendiente", "出金"] {
            XCTAssertFalse(ScreenshotParser.looksLikeAName(label, scripts: [.latin: 20, .japaneseOrChinese: 20]), label)
        }
    }

    // MARK: - (d) Evidence on the row or its group

    func testAnUnknownNameNeedsEvidenceOnItsRowOrItsGroup() {
        // A month's summary: a month and a span of days over category totals. No row has a day, a time or a mark.
        let summary = parse(StatementShot(inks: [StatementInk("2026年8月", y: 140, size: 30), StatementInk("（8月1日～8月31日）", y: 190, size: 20)]
            + row("住宅", "¥100,000", y: 260, under: "33.33%") + row("食費", "¥50,000", y: 360, under: "16.66%")
            + row("Tsuki Stationery", "¥24,000", y: 460, under: "8.00%")), "JPY")
        XCTAssertEqual(summary, [], describe(summary))
        // One row under its day's header is dated by it: that is the row's evidence.
        let single = parse(StatementShot(inks: [StatementInk("Nov 19, 2026", y: 140, size: 26, muted: true)] + row("Corner Bakery", "$4.20", y: 200)), "USD")
        XCTAssertEqual(names(single), ["Corner Bakery"], describe(single))
        // Accounts, pots and a card's holder by title are no merchants, however their amounts are marked.
        let overview = parse(StatementShot(inks: [StatementInk("Gesamter Kontostand (3/3)", y: 140, size: 24)]
            + row("Girokonto", "3.178,00 €", y: 200) + row("Alltag", "2.625,90 €", y: 300)
            + row("M. Paul Durand", "- 150,00 €", y: 400) + row("Mme. Anne Durand", "- 150,00 €", y: 500)), "EUR")
        XCTAssertEqual(overview, [], describe(overview))
        // On a page of payment codes, a titled person is someone paid.
        XCTAssertTrue(ScreenshotParser.looksLikeAName("Mr A Smith", scripts: [.latin: 10], payments: true))
        XCTAssertTrue(ScreenshotParser.isDateRange("2-8 Mar 2026") && ScreenshotParser.isDateRange("Nov 1 – Nov 30"))
        XCTAssertFalse(ScreenshotParser.isDateRange("15-11-2026") || ScreenshotParser.isDateRange("Nov 19, 2026"))
        XCTAssertTrue(ScreenshotParser.isAccountNumber("DE07 1203 0000 1367 7269 36") && ScreenshotParser.isAccountNumber("20-00-00 12345678"))
    }

    // MARK: - (e) Buttons; (f) money-in words; an icon beside a name

    func testAButtonRowIsNeverANameAndAnIconBesideANameIsNotPartOfIt() {
        let items = parse(StatementShot(inks: [StatementInk("Add money", x: 60, y: 140, size: 26), StatementInk("Move", x: 360, y: 140, size: 26),
                                               StatementInk("Details", x: 600, y: 140, size: 26), StatementInk("More", x: 880, y: 140, size: 26)]
            + row("Monthly fee", "-£4.99", y: 190, under: "Due in 2 days")
            + row("Rent", "-£1671.20", y: 300, under: "16:30 · Sam")
            + [StatementInk("41", x: 50, y: 400, size: 48)] + row("Lunch", "-£46.40", y: 410, under: "10:30 · Alex")), "GBP")
        XCTAssertEqual(names(items), ["Lunch", "Monthly fee", "Rent"], describe(items))
        XCTAssertFalse(items.contains { $0.name.lowercased().contains("move") || $0.name.contains("41") }, describe(items))
        XCTAssertTrue(ScreenshotParser.isButtonRow(ScreenshotParser.clusterLines(StatementShot(inks: [
            StatementInk("Menu", x: 60, y: 140, size: 24), StatementInk("Inbox", x: 300, y: 140, size: 24),
            StatementInk("Products", x: 560, y: 140, size: 24), StatementInk("Log out", x: 860, y: 140, size: 24)]).observations)[0]))
    }

    func testMoneyInWordsWinOverAPrintedMinus() {
        let items = parse(StatementShot(inks: [StatementInk("Tagesgeldkonto", y: 140, size: 26)]
            + row("Verdiente Zinsen", "- 50,96 €", y: 240, under: "Gestern") + row("Intérêts gagnés", "- 12,30 €", y: 360, under: "Hier")
            + row("Interest credited", "-$4.10", y: 480, under: "Yesterday") + row("Nordwind Markt", "- 27,59 €", y: 600, under: "Gestern")), "EUR")
        XCTAssertEqual(names(items), ["Nordwind Markt"], describe(items))
    }
}
