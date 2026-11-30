import CoreGraphics
import XCTest
@testable import Pausely

/// R17 (2026-11-29): the third set of real bank pictures, as rules on made-up screens with invented payees. A list of bills
/// or recurring charges (its heading says so, its rows carry days) carries its rows as repeating, with or without a price (a
/// bill stays a bill, shown unticked); two bills of the same amount stay two rows; a payment to the person's own card stays
/// out. A holding, a percentage, a share of
/// a whole, a spending category's total and an account's holder under its number are never charges.
final class ScreenshotBillsListTests: XCTestCase {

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

    private func names(_ items: [Item]) -> [String] { items.map(\.name).sorted() }

    /// A payee's block: its kind, its name, and under it a little apart its due day with the amount at the line's end.
    private func payee(_ kind: String, _ name: String, due: String, amount: String, y: CGFloat) -> [StatementInk] {
        [StatementInk(kind, x: 304, y: y, size: 18, muted: true), StatementInk(name, x: 304, y: y + 40, size: 28, bold: true),
         StatementInk(due, x: 304, y: y + 116, size: 21, muted: true), StatementInk(amount, x: 316, y: y + 114, size: 23, right: true)]
    }

    // MARK: - A list of bills

    func testAListOfBillsKeepsTwoBillsOfTheSameAmountAsTwoLikelyRowsAndLeavesTheCardRepaymentOut() {
        var inks = [StatementInk("Bill Pay", x: 280, y: 300, size: 34, bold: true),
                    StatementInk("All payees", x: 300, y: 380, size: 20), StatementInk("Need to pay", x: 520, y: 380, size: 20),
                    StatementInk("All activity", x: 740, y: 380, size: 20), StatementInk("Add a payee", x: 350, y: 460, size: 20)]
        inks += payee("Credit cards", "Northbank Card", due: "Due 12/25/26", amount: "$150.00", y: 540)
        inks += payee("Utilities", "Lakeside Cable", due: "Due 12/10/26", amount: "$64.50", y: 760)
        inks += payee("Utilities", "Harbor Energy", due: "Due 12/15/26", amount: "$64.50", y: 980)
        inks += [StatementInk("Accounts", x: 280, y: 1300, size: 18), StatementInk("Deposit", x: 420, y: 1300, size: 18),
                 StatementInk("Pay & Transfer", x: 530, y: 1300, size: 18), StatementInk("Explore", x: 690, y: 1300, size: 18),
                 StatementInk("Menu", x: 820, y: 1300, size: 18)]
        let items = parse(StatementShot(inks: inks), "USD")
        XCTAssertEqual(names(items), ["Harbor Energy", "Lakeside Cable"], describe(items))
        XCTAssertEqual(items.map(\.amount), [Decimal(string: "64.50"), Decimal(string: "64.50")], describe(items))
        XCTAssertEqual(items.first { $0.name == "Lakeside Cable" }?.renewalDate, day(2026, 12, 10), describe(items))
        XCTAssertEqual(items.first { $0.name == "Harbor Energy" }?.renewalDate, day(2026, 12, 15), describe(items))
        // Every row of a list of bills repeats; a bill is still a bill, shown unticked.
        XCTAssertEqual(items.first { $0.name == "Lakeside Cable" }?.doubt, nil, describe(items))
        XCTAssertEqual(items.first { $0.name == "Harbor Energy" }?.doubt, .aBill, describe(items))
    }

    func testAListOfBillsWithNoPricesCarriesItsPayeesWithTheirDaysAndNoInventedPrice() {
        var inks = [StatementInk("Lower your bills", x: 270, y: 700, size: 34, bold: true),
                    StatementInk("We typically have an 85% success rate lowering negotiable bills.", x: 200, y: 760, size: 18)]
        for (index, (logo, name, date)) in [("S", "Skyline TV", "August 3"), ("C", "Comet Mobile", "August 6"),
                                            ("R", "Ridge Fiber", "August 12")].enumerated() {
            let y = 900 + CGFloat(index) * 176
            inks += [StatementInk(logo, x: 200, y: y + 10, size: 52, bold: true), StatementInk(name, x: 318, y: y, size: 34, bold: true),
                     StatementInk("Lower for me ›", x: 210, y: y, size: 24, right: true), StatementInk(date, x: 318, y: y + 48, size: 30, muted: true)]
        }
        let items = parse(StatementShot(inks: inks), "USD")
        XCTAssertEqual(names(items), ["Comet Mobile", "Ridge Fiber", "Skyline TV"], describe(items))
        XCTAssertTrue(items.allSatisfy { $0.amount == nil && $0.doubt == nil }, describe(items))
        XCTAssertEqual(items.first { $0.name == "Skyline TV" }?.renewalDate, day(2026, 8, 3), describe(items))
        XCTAssertEqual(items.first { $0.name == "Ridge Fiber" }?.renewalDate, day(2026, 8, 12), describe(items))
    }

    func testARecurringListReadsNoLogoLetterOrEstimateMarkInANameAndInventsNoPrice() {
        let inks = [StatementInk("Recurring", x: 490, y: 300, size: 36, bold: true), StatementInk("+", x: 150, y: 296, size: 40, right: true),
                    StatementInk("Upcoming", x: 260, y: 380, size: 30), StatementInk("All", x: 800, y: 380, size: 30),
                    StatementInk("You have 3 recurring charges coming up within the next 7 days for $2,459.", x: 190, y: 560, size: 20),
                    StatementInk("COMING UP", x: 170, y: 700, size: 26, bold: true),
                    StatementInk("Sunfield Solar", x: 318, y: 800, size: 32, bold: true), StatementInk("~$59.03 :", x: 200, y: 795, size: 38, right: true),
                    StatementInk("Today", x: 318, y: 846, size: 30, muted: true),
                    StatementInk("R", x: 214, y: 975, size: 40, bold: true), StatementInk("Rent", x: 318, y: 960, size: 28, bold: true),
                    StatementInk("$2,400 :", x: 200, y: 955, size: 42, right: true), StatementInk("in 6 days", x: 318, y: 1004, size: 28, muted: true),
                    StatementInk("COMING LATER", x: 170, y: 1130, size: 26, bold: true),
                    StatementInk("Cloudbox", x: 318, y: 1230, size: 32, bold: true), StatementInk("$12.98 :", x: 200, y: 1225, size: 38, right: true),
                    StatementInk("in 8 days", x: 318, y: 1276, size: 30, muted: true),
                    StatementInk("Spinwell", x: 318, y: 2150, size: 32, bold: true)]
        let items = parse(StatementShot(inks: inks), "USD")
        XCTAssertEqual(names(items), ["Cloudbox", "Rent", "Sunfield Solar"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Rent" }?.amount, 2400, describe(items))
        XCTAssertEqual(items.first { $0.name == "Rent" }?.renewalDate, day(2026, 11, 29), describe(items))
        XCTAssertEqual(items.first { $0.name == "Sunfield Solar" }?.amount, Decimal(string: "59.03"), describe(items))
        XCTAssertEqual(items.first { $0.name == "Cloudbox" }?.renewalDate, day(2026, 12, 1), describe(items))
        XCTAssertEqual(items.first { $0.name == "Sunfield Solar" }?.doubt, nil, "every row of the list repeats: \(describe(items))")
        XCTAssertEqual(items.first { $0.name == "Rent" }?.doubt, .aBill, "rent is a bill: shown, not ticked: \(describe(items))")
    }

    /// Precision stays on an ordinary feed: a quick action among others is no list's heading, and a feed with its amounts
    /// hidden gives no rows.
    func testAQuickActionNamedForStandingOrdersMakesNoListOfBills() {
        let inks = [StatementInk("Girokonto", x: 400, y: 300, size: 26), StatementInk("•••••", x: 520, y: 340, size: 26),
                    StatementInk("Am 22.11.2026 aktualisiert", x: 390, y: 380, size: 22),
                    StatementInk("Geld senden", x: 170, y: 600, size: 20), StatementInk("Kontodetails", x: 370, y: 600, size: 20),
                    StatementInk("Umsätze", x: 590, y: 600, size: 20), StatementInk("Daueraufträge", x: 770, y: 600, size: 20),
                    StatementInk("22.11.2026", x: 160, y: 760, size: 24),
                    StatementInk("Feldkorn Markt", x: 270, y: 830, size: 28, bold: true), StatementInk("•••••", x: 200, y: 870, size: 24, right: true),
                    StatementInk("21.11.2026", x: 160, y: 1000, size: 24),
                    StatementInk("Elektro Brandt", x: 270, y: 1070, size: 28, bold: true),
                    StatementInk("Rechnung 74/569Z vom 21.11.2026", x: 270, y: 1110, size: 20, muted: true)]
        let shot = StatementShot(inks: inks)
        XCTAssertFalse(ScreenshotParser.isBillsList(ScreenshotParser.clusterLines(shot.observations), now: day(2026, 11, 23), calendar: calendar))
        let items = parse(shot, "EUR")
        XCTAssertEqual(items, [], describe(items))
        // Nor is the kind of payment under a row ("Card subscription", "Direct Debit · Ref …") a list's heading.
        let feed = StatementShot(inks: [StatementInk("Today", y: 200, size: 28, muted: true),
                                        StatementInk("Streamco", x: 130, y: 260, size: 30, bold: true), StatementInk("-£10.99", y: 260, size: 30, right: true),
                                        StatementInk("Direct Debit · Ref STREAMCO.COM", x: 130, y: 302, size: 24, muted: true),
                                        StatementInk("Yesterday", y: 400, size: 28, muted: true),
                                        StatementInk("Gamevault", x: 130, y: 460, size: 30, bold: true), StatementInk("-£14.99", y: 460, size: 30, right: true),
                                        StatementInk("Card subscription", x: 130, y: 502, size: 24, muted: true),
                                        StatementInk("Sat 21 Nov", y: 600, size: 28, muted: true)])
        XCTAssertFalse(ScreenshotParser.isBillsList(ScreenshotParser.clusterLines(feed.observations), now: day(2026, 11, 23), calendar: calendar))
    }

    // MARK: - Never a charge

    func testAHoldingAndItsPercentChangeAreNeverACharge() {
        var inks = [StatementInk("Holdings", x: 520, y: 500, size: 30, bold: true),
                    StatementInk("Stocks", x: 280, y: 580, size: 26), StatementInk("ETFs", x: 450, y: 580, size: 26),
                    StatementInk("Crypto", x: 590, y: 580, size: 26)]
        for (index, (ticker, price, count, change)) in [("KLM", "$231.13", "12.527 shares", "+ $111.08 (+92.52%)"),
                                                        ("ZRB", "$10.65", "0.157 shares", "- $24.55 (-69.75%)"),
                                                        ("QXP", "$415.96", "1.845 shares", "- $21.89 (-5.00%)")].enumerated() {
            let y = 680 + CGFloat(index) * 150
            inks += [StatementInk(ticker, x: 330, y: y, size: 30, bold: true), StatementInk(price, x: 250, y: y, size: 32, right: true),
                     StatementInk(count, x: 330, y: y + 46, size: 30, muted: true), StatementInk(change, x: 250, y: y + 46, size: 32, right: true)]
        }
        let items = parse(StatementShot(inks: inks), "CAD")
        XCTAssertEqual(items, [], describe(items))
        XCTAssertTrue(ScreenshotParser.statementMoneyFigures(in: "(-92.94%)").isEmpty)
    }

    func testASpendingCategorysTotalIsNeverACharge() {
        let budget = parse(StatementShot(inks: [StatementInk("- 256,00€", x: 220, y: 1300, size: 48, bold: true),
                                                StatementInk("Dépenses", x: 250, y: 1370, size: 36),
                                                StatementInk("Achats & shopping", x: 550, y: 1550, size: 34),
                                                StatementInk("- 173,00€", x: 80, y: 1550, size: 36, right: true),
                                                StatementInk("11%", x: 550, y: 1605, size: 22)]), "EUR")
        XCTAssertEqual(budget, [], describe(budget))
        let spending = parse(StatementShot(inks: [StatementInk("Your spending", x: 320, y: 900, size: 26, bold: true),
                                                  StatementInk("Dec 2025", x: 620, y: 980, size: 22),
                                                  StatementInk("$3,723.22", x: 520, y: 1380, size: 40, bold: true),
                                                  StatementInk("• Shopping", x: 160, y: 1680, size: 40), StatementInk("$350.23", x: 160, y: 1680, size: 38, right: true),
                                                  StatementInk("• Food / Drink", x: 160, y: 1800, size: 36), StatementInk("$325.33", x: 160, y: 1800, size: 38, right: true)]),
                             "USD")
        XCTAssertEqual(spending, [], describe(spending))
    }

    func testAnAccountsHolderAndBalanceUnderItsNumberAreNeverARow() {
        let inks = [StatementInk("Konten und Karten", x: 60, y: 1380, size: 32, bold: true), StatementInk("791,23 €", x: 300, y: 1380, size: 36, right: true),
                    StatementInk("Girokonto Komfort", x: 140, y: 1450, size: 30, bold: true),
                    StatementInk("DE99 1234 5678 9012 3456 78", x: 140, y: 1500, size: 22),
                    StatementInk("Mara Lindqvist", x: 140, y: 1532, size: 22), StatementInk("2.147,48 €", x: 300, y: 1525, size: 34, right: true),
                    StatementInk("Darlehenskonto", x: 140, y: 1610, size: 28, bold: true),
                    StatementInk("DE99 9876 5432 1098 7654 32", x: 140, y: 1645, size: 20),
                    StatementInk("Mara Lindqvist", x: 140, y: 1675, size: 22),
                    StatementInk("-1.356,25 €", x: 300, y: 1705, size: 36, right: true),
                    StatementInk("Weitere Konten hinzufügen", x: 240, y: 1800, size: 30)]
        let items = parse(StatementShot(inks: inks), "EUR")
        XCTAssertEqual(items, [], describe(items))
    }
}
