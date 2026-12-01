import CoreGraphics
import XCTest
@testable import Pausely

/// R20 (2026-11-30): the fifth set of real pictures, as rules on made-up screens with invented payees. A row's detail is
/// never its name; a navigation bar is no row; a period written under a card's amount is the row's; a labelled date and an
/// account's tile are the account's; an amount cut by the edge is not read; a state that says a payment never happened
/// keeps the row out, and a one-time payment never repeats; a budget's progress makes its row a budget's line.
final class ScreenshotRowDetailRuleTests: XCTestCase {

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

    /// A payee's name, and under it its detail with the amount at the line's end.
    private func payee(_ name: String, _ detail: String, _ amount: String, y: CGFloat) -> [StatementInk] {
        [StatementInk(name, x: 200, y: y, size: 34, bold: true), StatementInk(detail, x: 200, y: y + 44, size: 30, muted: true),
         StatementInk(amount, x: 210, y: y + 44, size: 32, right: true)]
    }

    // MARK: - (a) A row's detail is never its name

    func testARowsDetailIsNeverItsNameAndAOneTimePaymentNeverRepeats() {
        var inks = [StatementInk("<", x: 220, y: 300, size: 44), StatementInk("Manage payments", x: 380, y: 300, size: 30),
                    StatementInk("Edit", x: 220, y: 300, size: 30, right: true)]
        inks += [StatementInk("One-time payments", x: 200, y: 450, size: 30, bold: true)] + payee("Tom Weller", "Due on 05 Jul 2025", "£50.00", y: 520)
        inks += [StatementInk("Standing orders", x: 200, y: 680, size: 30, bold: true)] + payee("Lakeview Lettings", "Due on 01 Jul 2025", "£400.00", y: 750)
        inks += [StatementInk("Direct Debits", x: 200, y: 910, size: 30, bold: true)] + payee("Ridgeway Gas", "Last paid on 01 Mar 2025", "£100.00", y: 980)
            + payee("Harbour Streaming", "Last paid on 01 Jan 2025", "£100.00", y: 1120)
        let items = parse(StatementShot(inks: inks), "GBP")
        XCTAssertEqual(items.map(\.name).sorted(), ["Harbour Streaming", "Lakeview Lettings", "Ridgeway Gas", "Tom Weller"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Ridgeway Gas" }?.renewalDate, day(2025, 3, 1), describe(items))
        XCTAssertEqual(items.first { $0.name == "Tom Weller" }?.doubt, .mayNotRepeat, "one-time: \(describe(items))")
        XCTAssertEqual(items.first { $0.name == "Harbour Streaming" }?.doubt, nil, "a direct debit repeats: \(describe(items))")
        XCTAssertFalse(items.contains { $0.knownService }, "no name here is a service the catalog knows: \(describe(items))")
        for detail in ["Last paid on 01 Jan", "Scheduled payment", "Due on 01 Jul 2025", "Nächste Zahlung 3. Dez", "Prochain prélèvement le 5"] {
            XCTAssertFalse(ScreenshotParser.looksLikeAName(detail, scripts: [.latin: 20]), detail)
        }
    }

    // MARK: - (b), (e) Cards, and the period written on them

    func testACardsPeriodUnderItsAmountIsTheRowsPeriod() {
        var inks = [StatementInk("Active", x: 360, y: 640, size: 30), StatementInk("Inactive", x: 690, y: 640, size: 30)]
        for (index, (name, amount, period)) in [("Streamwell", "$9.99", "Monthly"), ("Cloudkeep", "$49.99", "Yearly"),
                                                ("Pagefold", "$14.99", "Monthly")].enumerated() {
            let y = 780 + CGFloat(index) * 170
            // The amount at the card's top right, over its period; the name beside the period, a little lower.
            inks += [StatementInk(amount, x: 230, y: y, size: 36, right: true, bold: true),
                     StatementInk(name, x: 360, y: y + 40, size: 32, bold: true), StatementInk(period, x: 230, y: y + 44, size: 30, right: true)]
        }
        // The title in a navigation bar, as such an app draws it: never a row's name.
        let bar = [StatementInk("<", x: 230, y: 540, size: 44), StatementInk("Subscriptions", x: 470, y: 540, size: 34, bold: true),
                   StatementInk("Add", x: 230, y: 540, size: 32, right: true)]
        let items = parse(StatementShot(inks: bar + inks), "USD")
        XCTAssertEqual(items.map(\.name).sorted(), ["Cloudkeep", "Pagefold", "Streamwell"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Cloudkeep" }?.frequency, .yearly, describe(items))
        XCTAssertEqual(items.first { $0.name == "Cloudkeep" }?.amount, Decimal(string: "49.99"), describe(items))
        XCTAssertEqual(items.first { $0.name == "Streamwell" }?.frequency, .monthly, describe(items))
    }

    // MARK: - (c), (d) The account's, and what is cut

    func testALabelledDateAndAnAccountsTileAreNeverARow() {
        let loan = parse(StatementShot(inks: [StatementInk("Personal Finance", x: 200, y: 900, size: 30, bold: true),
                                              StatementInk("SAR 75,000.00", x: 200, y: 900, size: 30, right: true),
                                              StatementInk("Next installment: 20/06/2026", x: 200, y: 950, size: 24),
                                              StatementInk("SAR 1,750.00", x: 200, y: 950, size: 28, right: true)]), "SAR")
        XCTAssertEqual(loan, [], describe(loan))
        let card = parse(StatementShot(inks: [StatementInk("4772 1330 6949 2806", x: 260, y: 800, size: 30),
                                              StatementInk("12/16", x: 230, y: 800, size: 24, right: true),
                                              StatementInk("Credit line", x: 200, y: 900, size: 28),
                                              StatementInk("$ 10,000.00", x: 200, y: 900, size: 32, right: true)]), "MXN")
        XCTAssertEqual(card, [], describe(card))
        let tiles = parse(StatementShot(inks: [StatementInk("MONDAY, NOV 23", x: 250, y: 600, size: 28),
                                               StatementInk("Welcome, Sam.", x: 250, y: 650, size: 40),
                                               StatementInk("Northfield Bank", x: 330, y: 900, size: 26),
                                               StatementInk("Credit card ...2110", x: 280, y: 950, size: 30),
                                               StatementInk("$500.99", x: 330, y: 950, size: 34, right: true)]), "USD")
        XCTAssertEqual(tiles, [], describe(tiles))
    }

    func testAnAmountCutByTheEdgeOrSomethingOverItIsNotRead() {
        XCTAssertTrue(ScreenshotParser.statementMoneyFigures(in: "Scheduled payment $2,3C").isEmpty)
        XCTAssertTrue(ScreenshotParser.statementMoneyFigures(in: "Scheduled payment $74.3").isEmpty)
        XCTAssertTrue(ScreenshotParser.statementMoneyFigures(in: "Scheduled payment $1,2…").isEmpty)
        XCTAssertEqual(ScreenshotParser.statementMoneyFigures(in: "Scheduled payment $9.99").first?.money.amount, Decimal(string: "9.99"))
        XCTAssertEqual(ScreenshotParser.statementMoneyFigures(in: "12.99EUR").first?.money.amount, Decimal(string: "12.99"))
        XCTAssertEqual(ScreenshotParser.statementMoneyFigures(in: "1.234,56 €").first?.money.amount, Decimal(string: "1234.56"))
    }

    // MARK: - States, and a budget's lines

    func testAStateThatSaysAPaymentNeverHappenedKeepsItsRowOut() {
        let items = parse(StatementShot(inks: [StatementInk("Recent Activity", x: 200, y: 700, size: 30, bold: true),
                                               StatementInk("Mara Lin", x: 280, y: 780, size: 30, bold: true),
                                               StatementInk("-$100.00 >", x: 220, y: 780, size: 30, right: true),
                                               StatementInk("11/20/2026", x: 280, y: 815, size: 22), StatementInk("Sent", x: 250, y: 815, size: 22, right: true),
                                               StatementInk("Oak Studio LLC", x: 280, y: 920, size: 30, bold: true),
                                               StatementInk("$132.87 >", x: 220, y: 920, size: 30, right: true),
                                               StatementInk("11/20/2026", x: 280, y: 955, size: 22), StatementInk("Expired", x: 250, y: 955, size: 22, right: true)]),
                          "USD")
        XCTAssertEqual(items.map(\.name), ["Mara Lin"], describe(items))
    }

    /// A subscription's row: its name and price on one line, how often under them.
    private func subscriptionRow(_ name: String, _ amount: String, _ period: String, y: CGFloat) -> [StatementInk] {
        [StatementInk(name, x: 200, y: y, size: 32, bold: true), StatementInk(amount, x: 200, y: y, size: 32, right: true),
         StatementInk(period, x: 200, y: y + 44, size: 26, muted: true)]
    }

    /// A section's heading right under a list's last row ("Cancelled" under the one row of "Active") heads the rows below
    /// it. Read as that row's state, it kept the active row off the review, and nobody saw it. (A list read as a feed
    /// spaces its lines anew; a section of one priced row is read line by line, as here.)
    func testASectionsHeadingUnderTheLastRowLeavesThatRowIn() {
        for (active, heading, period, amount, currency, price) in [
            ("Active", "Cancelled", "Monthly", "$9.99", "USD", "9.99"),
            ("Aktiv", "Abgelaufen", "Monatlich", "9,99 €", "EUR", "9.99"),
            ("有効", "期限切れ", "毎月", "¥980", "JPY", "980"),
            ("نشطة", "ملغاة", "شهري", "SAR 29.99", "SAR", "29.99")
        ] {
            let inks = [StatementInk(active, x: 200, y: 500, size: 30, bold: true)] + subscriptionRow("Streamwell", amount, period, y: 580)
                + [StatementInk(heading, x: 200, y: 760, size: 30, bold: true), StatementInk("Pagefold", x: 200, y: 840, size: 32, bold: true)]
            let items = parse(StatementShot(inks: inks), currency)
            let row = items.first { $0.name == "Streamwell" }
            XCTAssertEqual(row?.amount, Decimal(string: price), "\(heading): \(describe(items))")
            XCTAssertEqual(row?.isCancelled, false, "\(heading): \(describe(items))")
        }
    }

    /// The same word right under its own row, nearer it than the next row, is that row's state: the row stays out, read
    /// line by line (one priced row) or as a feed.
    func testAStateUnderItsOwnRowStillKeepsItOut() {
        let top = [StatementInk("Payments", x: 200, y: 500, size: 30, bold: true)] + subscriptionRow("Streamwell", "$9.99", "Monthly", y: 580)
            + [StatementInk("Expired", x: 200, y: 668, size: 26, muted: true)]
        let alone = parse(StatementShot(inks: top + [StatementInk("Pagefold", x: 200, y: 780, size: 32, bold: true)]), "USD")
        XCTAssertFalse(alone.contains { $0.name == "Streamwell" }, describe(alone))
        let feed = parse(StatementShot(inks: top + subscriptionRow("Cloudkeep", "$4.99", "Monthly", y: 780)), "USD")
        XCTAssertFalse(feed.contains { $0.name == "Streamwell" }, describe(feed))
        XCTAssertTrue(feed.contains { $0.name == "Cloudkeep" }, describe(feed))
    }

    func testABudgetsProgressUnderARowMakesItABudgetsLine() {
        let items = parse(StatementShot(inks: [StatementInk("Category budgets", x: 230, y: 1700, size: 30, bold: true),
                                               StatementInk("Dining Out", x: 380, y: 1800, size: 32), StatementInk("-$91.37", x: 270, y: 1800, size: 34, right: true),
                                               StatementInk("$309 left of $400", x: 380, y: 1850, size: 26),
                                               StatementInk("Learning", x: 380, y: 1950, size: 32), StatementInk("-$45.10", x: 270, y: 1950, size: 34, right: true),
                                               StatementInk("$154 left of $200", x: 380, y: 2000, size: 26)]), "USD")
        XCTAssertEqual(items, [], describe(items))
    }
}
