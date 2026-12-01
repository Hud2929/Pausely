import CoreGraphics
import XCTest
@testable import Pausely

/// R18 (2026-11-30): what the iPhone's own text reader gives that the simulator's did not, as rules on made-up screens with
/// invented merchants. A logo's small lettering beside the name it spells is read once; what shows under a tab bar at the
/// foot of the page is cut off and never a row. R21 (2026-12-01): the yen sign read as one letter is still yen.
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

    private func runs(_ read: [(String, CGFloat, CGFloat, CGFloat, CGFloat)]) -> [ScreenshotParser.TextObservation] {
        read.map { .init(text: $0.0, boundingBox: CGRect(x: $0.1, y: $0.2, width: $0.3, height: $0.4)) }
    }

    /// What iOS 27's reader on an iPhone 14 Pro Max returned for the drawn holdouts C2 and H6 (`StatementHoldout`): every
    /// yen sign but two read as a letter ("-980H", "1,490F", "648Ґ"). The rows are those the simulator reads.
    func testTheYenSignReadAsALetterIsStillYen() {
        let activity = runs([("入出金明細", 0.046, 0.923, 0.167, 0.021), ("11月20日", 0.044, 0.873, 0.104, 0.018),
                             ("ネットフリックス", 0.046, 0.844, 0.221, 0.016), ("セブン銀行ATM", 0.046, 0.799, 0.205, 0.017),
                             ("11月18日", 0.043, 0.747, 0.099, 0.017), ("給与カ）アクメ", 0.046, 0.716, 0.205, 0.019),
                             ("SPOTIFY AB", 0.046, 0.671, 0.167, 0.020), ("アマゾンプライム", 0.049, 0.628, 0.216, 0.015),
                             ("-1,490円", 0.832, 0.842, 0.117, 0.019), ("-10,000円", 0.814, 0.798, 0.134, 0.016),
                             ("+285,000 H", 0.787, 0.715, 0.161, 0.018), ("-980H", 0.850, 0.673, 0.099, 0.015),
                             ("-600F", 0.847, 0.628, 0.098, 0.015)])
        let fromActivity = ScreenshotParser.parse(pages: [activity], defaultCurrency: "JPY", now: day(2026, 11, 23), calendar: calendar)
        XCTAssertEqual(Set(fromActivity.compactMap(\.amount)), Set(["1490", "10000", "980", "600"].compactMap { Decimal(string: $0) }),
                       "the salary stays out: \(describe(fromActivity))")
        XCTAssertTrue(fromActivity.allSatisfy { $0.currency == "JPY" }, describe(fromActivity))
        let statement = runs([("ご利用明細", 0.049, 0.923, 0.161, 0.020), ("2026/11/20", 0.044, 0.863, 0.139, 0.018),
                              ("2026/11/18", 0.044, 0.822, 0.137, 0.018), ("2026/11/15", 0.044, 0.782, 0.137, 0.018),
                              ("2026/11/10", 0.044, 0.741, 0.137, 0.016), ("NETFLIX.COM", 0.254, 0.865, 0.169, 0.016),
                              ("SPOTIFY", 0.251, 0.824, 0.109, 0.016), ("セブン-イレブン", 0.254, 0.783, 0.183, 0.015),
                              ("AMAZON PRIME", 0.254, 0.741, 0.194, 0.016), ("1,490F", 0.857, 0.863, 0.092, 0.018),
                              ("980F", 0.877, 0.824, 0.071, 0.015), ("648Ґ", 0.874, 0.783, 0.074, 0.015),
                              ("600H", 0.874, 0.743, 0.074, 0.013)])
        let fromStatement = ScreenshotParser.parse(pages: [statement], defaultCurrency: "JPY", now: day(2026, 11, 23), calendar: calendar)
        XCTAssertEqual(fromStatement.first { $0.name == "Netflix" }?.amount, 1490, describe(fromStatement))
        XCTAssertEqual(fromStatement.first { $0.name == "Spotify" }?.amount, 980, describe(fromStatement))
        XCTAssertEqual(fromStatement.first { $0.name.contains("Prime") }?.amount, 600, describe(fromStatement))
        XCTAssertEqual(fromStatement.first { $0.name.contains("Prime") }?.renewalDate, day(2026, 11, 10), describe(fromStatement))
    }

    /// The rule reads the yen sign only: not for another reader, not "P" (a shop's points), not a word after the number.
    func testOnlyAYenReadersSignIsReadFromALetter() {
        let read = { (text: String, reader: String) in
            ScreenshotParser.withYenSignRead([.init(text: text, boundingBox: CGRect(x: 0.8, y: 0.5, width: 0.1, height: 0.02))], reader: reader)[0].text
        }
        XCTAssertEqual(read("-980H", "JPY"), "-980 JPY")
        XCTAssertEqual(read("1,490F", "JPY"), "1,490 JPY")
        XCTAssertEqual(read("648Ґ", "JPY"), "648 JPY")
        XCTAssertEqual(read("-980H", "USD"), "-980H", "another reader's page")
        XCTAssertEqual(read("-980H", "EUR"), "-980H", "another reader's page")
        XCTAssertEqual(read("100P", "JPY"), "100P", "a shop's points")
        XCTAssertEqual(read("980 Hotel", "JPY"), "980 Hotel", "a word after the number")
        XCTAssertEqual(read("12H", "JPY"), "12H", "two digits, no sign and no group: an hour, a size")
        XCTAssertEqual(read("-980h", "JPY"), "-980h", "only the shapes the reader makes of the sign")
        let points = ScreenshotParser.parse(pages: [runs([("ポイント", 0.05, 0.8, 0.2, 0.02), ("100P", 0.85, 0.8, 0.08, 0.02),
                                                          ("セブン-イレブン", 0.05, 0.75, 0.2, 0.02), ("500P", 0.85, 0.75, 0.08, 0.02)])],
                                            defaultCurrency: "JPY", now: day(2026, 11, 23), calendar: calendar)
        XCTAssertEqual(points, [], describe(points))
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
