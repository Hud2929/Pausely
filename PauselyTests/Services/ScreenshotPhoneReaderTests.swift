import CoreGraphics
import XCTest
@testable import Pausely

/// R18 (2026-11-30): what the iPhone's own text reader gives that the simulator's did not, as rules on made-up screens with
/// invented merchants. A logo's small lettering beside the name it spells is read once; what shows under a tab bar at the
/// foot of the page is cut off and never a row.
final class ScreenshotPhoneReaderTests: XCTestCase {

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

    func testALogosOwnLetteringBesideTheNameIsReadOnce() {
        var inks = [StatementInk("Recent activity", y: 300, size: 34, bold: true)]
        for (index, (name, amount, date)) in [("Streamwell", "-$11.99", "Nov 20"), ("Northgate Gym", "-$45.00", "Nov 18")].enumerated() {
            let y = 400 + CGFloat(index) * 150
            inks += [StatementInk(name, x: 60, y: y + 14, size: 11), StatementInk(name, x: 200, y: y, size: 32, bold: true),
                     StatementInk(amount, y: y, size: 32, right: true), StatementInk(date, x: 200, y: y + 48, size: 24, muted: true)]
        }
        let items = parse(StatementShot(inks: inks), "USD")
        XCTAssertEqual(items.map(\.name).sorted(), ["Northgate Gym", "Streamwell"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Streamwell" }?.renewalDate, day(2026, 11, 20), describe(items))
        // A list of bills with no prices is read line by line, where nothing else would take the lettering out.
        var bills = [StatementInk("Lower your bills", x: 270, y: 700, size: 34, bold: true)]
        for (index, (name, date)) in [("Skyline TV", "August 3"), ("Ridge Fiber", "August 12")].enumerated() {
            let y = 900 + CGFloat(index) * 176
            bills += [StatementInk(name, x: 190, y: y + 14, size: 11), StatementInk(name, x: 318, y: y, size: 34, bold: true),
                      StatementInk(date, x: 318, y: y + 48, size: 30, muted: true)]
        }
        let listed = parse(StatementShot(inks: bills), "USD")
        XCTAssertEqual(listed.map(\.name).sorted(), ["Ridge Fiber", "Skyline TV"], describe(listed))
    }

    func testNothingUnderATabBarAtThePagesFootIsARow() {
        let inks = [StatementInk("Letzte Umsätze", y: 1500, size: 34, bold: true),
                    StatementInk("Stadtwerke Nordheim", x: 130, y: 1600, size: 30, bold: true), StatementInk("-42,00 €", y: 1600, size: 30, right: true),
                    StatementInk("21.11.2026", x: 130, y: 1642, size: 24, muted: true),
                    StatementInk("Start", x: 180, y: 1960, size: 20), StatementInk("Produkte", x: 420, y: 1960, size: 20),
                    StatementInk("Services", x: 650, y: 1960, size: 20), StatementInk("Profil", x: 900, y: 1960, size: 20),
                    StatementInk("Paketgebühr", x: 130, y: 2040, size: 30, bold: true), StatementInk("7,50-", y: 2040, size: 30, right: true),
                    StatementInk("Abrechnung 30.10.2026", x: 130, y: 2090, size: 24, muted: true)]
        let items = parse(StatementShot(inks: inks), "EUR")
        XCTAssertEqual(items.map(\.name), ["Stadtwerke Nordheim"], describe(items))
        XCTAssertEqual(items.first?.amount, Decimal(string: "42.00"), describe(items))
    }
}
