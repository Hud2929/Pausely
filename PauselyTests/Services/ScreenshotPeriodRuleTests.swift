import CoreGraphics
import XCTest
@testable import Pausely

/// R19 (2026-11-30): the fourth set of real pictures, as rules on made-up screens with invented merchants. A heading that
/// names a period is no day; a phrase of how often or how much is no name; a name the catalog does not know is likely only
/// on a list of recurring payments or filed so by the bank; contracts and fixed costs head such a list; two cards side by
/// side are read one after the other; a state before a row's day is still its day.
final class ScreenshotPeriodRuleTests: XCTestCase {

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

    // MARK: - (a) A period is no day

    func testAPeriodHeadingDatesNoRowAndGivesNoEvidence() {
        var inks = [StatementInk("Spending", x: 500, y: 300, size: 32, bold: true), StatementInk("$2,638.61", x: 260, y: 420, size: 60, bold: true),
                    StatementInk("1 Jun - Today", x: 480, y: 700, size: 26)]
        for (index, (name, amount, count)) in [("Wellbeing", "$949.00", "22 Transactions"), ("Getaways", "$158.32", "3 Transactions"),
                                               ("Hobbies", "$26.39", "2 Transactions")].enumerated() {
            inks += row(name, amount, y: 800 + CGFloat(index) * 120, under: count)
        }
        let breakdown = parse(StatementShot(inks: inks), "AUD")
        XCTAssertEqual(breakdown, [], describe(breakdown))
        // A chart's axis is no day either: three days on one line.
        let axis = parse(StatementShot(inks: [StatementInk("1 Mar", x: 200, y: 700, size: 26), StatementInk("16 Mar", x: 560, y: 700, size: 26),
                                              StatementInk("31 Mar", x: 900, y: 700, size: 26)]
            + row("Garden pot", "£100.00", y: 820, under: "1 Transaction") + row("Weekend away", "£68.40", y: 940, under: "5 Transactions")), "GBP")
        XCTAssertEqual(axis, [], describe(axis))
    }

    // MARK: - (c) How often or how much is never a name

    func testAPhraseOfHowOftenOrHowMuchIsNeverAName() {
        for phrase in ["Par mois", "Planned Spend", "Other Spend", "Overspent", "Monatlich", "Per month", "Left this month", "Évolution depuis le"] {
            XCTAssertFalse(ScreenshotParser.looksLikeAName(phrase, scripts: [.latin: 20]), phrase)
        }
        XCTAssertTrue(ScreenshotParser.looksLikeAName("Pret A Manger", scripts: [.latin: 20]))
        XCTAssertTrue(ScreenshotParser.looksLikeAName("Bank of the West", scripts: [.latin: 20]))
        let plan = parse(StatementShot(inks: [StatementInk("Capacité d'épargne", x: 200, y: 1500, size: 30)]
            + row("3 derniers mois", "2 600 €", y: 1600) + row("Par mois", "867 €", y: 1700)
            + row("Évolution depuis le", "186 €", y: 1850, under: "24 février 2023")
            + [StatementInk("Lumo", x: 240, y: 300, size: 40, bold: true), StatementInk("Get $30", x: 250, y: 300, size: 26, right: true)]), "EUR")
        XCTAssertEqual(plan, [], describe(plan))
    }

    // MARK: - (d), (e) Likely needs a list of recurring payments

    func testANameTheCatalogDoesNotKnowIsLikelyOnlyOnAListOfRecurringPayments() {
        let feed = parse(StatementShot(inks: [StatementInk("Transactions", y: 140, size: 40, bold: true)]
            + row("Brightwave Gym", "-£45.00", y: 260, under: "12 Nov · Monthly") + row("Corner Deli", "-£6.20", y: 400, under: "11 Nov")), "GBP")
        XCTAssertEqual(feed.first { $0.name == "Brightwave Gym" }?.doubt, .mayNotRepeat, "how often alone is not enough: \(describe(feed))")
        let contracts = parse(StatementShot(inks: [StatementInk("Verträge", y: 140, size: 44, bold: true),
                                                   StatementInk("Monatlich", x: 60, y: 300, size: 28), StatementInk("1.102,00 €", y: 300, size: 28, right: true)]
            + row("Wohnbau Nord", "-786,22 €", y: 400, under: "Miete") + row("Funkwerk Mobil", "-35,67 €", y: 520, under: "Mobilfunk")
            + row("Stadtwerk Ost", "-176,81 €", y: 640, under: "Strom")), "EUR")
        XCTAssertEqual(contracts.map(\.name).sorted(), ["Funkwerk Mobil", "Stadtwerk Ost", "Wohnbau Nord"], describe(contracts))
        XCTAssertEqual(contracts.first { $0.name == "Funkwerk Mobil" }?.doubt, nil, "a contract repeats: \(describe(contracts))")
        XCTAssertEqual(contracts.first { $0.name == "Wohnbau Nord" }?.doubt, .aBill, "its kind says rent: \(describe(contracts))")
        XCTAssertEqual(contracts.first { $0.name == "Stadtwerk Ost" }?.doubt, .aBill, "its kind says electricity: \(describe(contracts))")
        XCTAssertTrue(ScreenshotParser.isBill("Gobierno de España"))
        XCTAssertTrue(ScreenshotParser.isBill("Kfz-Steuer"))
    }

    // MARK: - Layout

    func testTwoCardsSideBySideAreReadOneAfterTheOther() {
        let inks = [StatementInk("Próximos recibos", x: 260, y: 900, size: 34, bold: true),
                    StatementInk("1 DIC", x: 260, y: 1000, size: 26), StatementInk("5 DIC", x: 730, y: 1000, size: 26),
                    StatementInk("Lumina Energía", x: 260, y: 1045, size: 30, bold: true), StatementInk("Ondaplay", x: 730, y: 1045, size: 30, bold: true),
                    StatementInk("125,99€", x: 260, y: 1095, size: 40), StatementInk("11,99€", x: 730, y: 1095, size: 40)]
        let items = parse(StatementShot(inks: inks), "EUR")
        XCTAssertEqual(items.map(\.name).sorted(), ["Lumina Energía", "Ondaplay"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Lumina Energía" }?.amount, Decimal(string: "125.99"), describe(items))
        XCTAssertEqual(items.first { $0.name == "Ondaplay" }?.amount, Decimal(string: "11.99"), describe(items))
        XCTAssertEqual(items.first { $0.name == "Ondaplay" }?.renewalDate.map { calendar.component(.day, from: $0) }, 5, describe(items))
        XCTAssertEqual(items.first { $0.name == "Lumina Energía" }?.renewalDate.map { calendar.component(.day, from: $0) }, 1, describe(items))
    }

    func testAStateBeforeARowsDayIsStillItsDay() {
        let items = parse(StatementShot(inks: [StatementInk("Transactions", x: 330, y: 1700, size: 30, bold: true)]
            + [StatementInk("Northline Air", x: 420, y: 1780, size: 28, bold: true), StatementInk("80.99 USD", x: 330, y: 1780, size: 28, right: true),
               StatementInk("Spent • September 22", x: 420, y: 1820, size: 22, muted: true)]), "GBP")
        XCTAssertEqual(items.map(\.name), ["Northline Air"], describe(items))
        XCTAssertEqual(items.first?.currency, "USD", describe(items))
        XCTAssertEqual(items.first?.renewalDate, day(2026, 9, 22), describe(items))
    }
}
