import UIKit
import XCTest
@testable import Pausely

/// The held-out screens (`StatementHoldout`), each read twice: as drawn (`observations`, one box per run) and live
/// (drawn to a picture and read by Vision). Both readings are held to the same expectations, written before the parser
/// read any of them. Every case also holds the invariant: every amount shown is one of the screen's charges, and no row
/// is named after a title, a header, a chip, a tab, a status word or a line under a row.
final class ScreenshotHoldoutTests: XCTestCase {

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

    func describe(_ items: [Item]) -> String { StatementCorpus.describe(items, calendar: calendar) }

    func parse(_ shot: StatementShot, _ currency: String, label: String) -> [Item] {
        let items = ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: currency, now: now, calendar: calendar)
        print("HOLDOUT \(label) parser: \(describe(items))")
        return items
    }

    func scan(_ shot: StatementShot, _ currency: String, label: String) async throws -> [Item] {
        let observations = try await ScreenshotOCR.recognizeText(in: try XCTUnwrap(shot.picture().pngData()))
        let items = ScreenshotParser.parse(pages: [observations], defaultCurrency: currency, now: now, calendar: calendar)
        let drawn = Set(shot.inks.map(\.text))
        print("HOLDOUT \(label) live vision: \(observations.map(\.text))")
        print("HOLDOUT \(label) live not as drawn: \(observations.map(\.text).filter { !drawn.contains($0) })")
        print("HOLDOUT \(label) live: \(describe(items))")
        return items
    }

    // MARK: - What every case holds

    /// Lowercased letters and digits, so "Total Checking (...4821)" and "total checking" are compared as one.
    func bare(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Every amount shown is a charge on the screen, and no row is named after the screen's own words around the rows.
    /// `rowNames`: the rows' own names, which a subline may repeat ("Direct Debit · Ref NETFLIX.COM" under "Netflix"): a
    /// row named for itself is not named after its subline.
    func assertInvariant(_ items: [Item], charges: [String], notNames: [String], rowNames: [String] = [],
                                 file: StaticString = #filePath, line: UInt = #line) {
        let allowed = Set(charges.compactMap { Decimal(string: $0) })
        for item in items {
            if let amount = item.amount {
                XCTAssertTrue(allowed.contains(amount), "\(item.name) shows \(amount), not a charge on the screen: \(describe(items))",
                              file: file, line: line)
            }
            let name = bare(item.name)
            XCTAssertFalse(name.count < 2, "a row with no name: \(describe(items))", file: file, line: line)
            if rowNames.map(bare).contains(where: { $0.contains(name) }) { continue }
            for words in notNames.map(bare) where !words.isEmpty {
                let namedAfter = name == words || (name.count >= 3 && words.contains(name)) || (words.count >= 4 && name.contains(words))
                XCTAssertFalse(namedAfter, "\(item.name) is named after the screen's \"\(words)\": \(describe(items))", file: file, line: line)
            }
        }
    }

    /// The row with this name, in any case.
    func named(_ items: [Item], _ name: String) -> Item? {
        items.first { $0.name.lowercased() == name.lowercased() }
    }

    /// The row whose name holds any of these, in any case.
    func containing(_ items: [Item], _ words: String...) -> Item? {
        items.first { item in words.contains { item.name.lowercased().contains($0.lowercased()) } }
    }

    /// "If shown": the row may be absent. A row named for it shows its amount, and the row at that amount is never a likely
    /// subscription and never starts ticked (`eitherSection`: the case allows it to be either). `orBill`: the second batch's
    /// rule, where a row shown as a bill is not likely either.
    func assertIfShown(_ items: [Item], _ words: [String], at amount: String, eitherSection: Bool = false, orBill: Bool = false,
                               file: StaticString = #filePath, line: UInt = #line) {
        for item in items where words.contains(where: { item.name.lowercased().contains($0.lowercased()) }) {
            XCTAssertEqual(item.amount, Decimal(string: amount), "\(item.name): \(describe(items))", file: file, line: line)
        }
        guard !eitherSection, let item = items.first(where: { $0.amount == Decimal(string: amount) }) else { return }
        let notLikely: [ScreenshotParser.Doubt] = orBill ? [.mayNotRepeat, .aBill] : [.mayNotRepeat]
        XCTAssertTrue(item.doubt.map(notLikely.contains) ?? false,
                      "\(item.name) at \(amount) must not look like a subscription: \(describe(items))", file: file, line: line)
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(item, existing: nil, keptForLater: false),
                       "\(item.name) at \(amount) must not start ticked", file: file, line: line)
    }

    func assertRow(_ item: Item?, _ amount: String, _ date: Date, noDoubt: Bool = true, currency: String? = nil,
                           _ items: [Item], file: StaticString = #filePath, line: UInt = #line) {
        guard let item else { return XCTFail("missing a row at \(amount): \(describe(items))", file: file, line: line) }
        XCTAssertEqual(item.amount, Decimal(string: amount), "\(item.name): \(describe(items))", file: file, line: line)
        XCTAssertEqual(item.renewalDate, date, "\(item.name)'s day: \(describe(items))", file: file, line: line)
        if noDoubt { XCTAssertNil(item.doubt, "\(item.name) is a subscription: \(describe(items))", file: file, line: line) }
        if let currency { XCTAssertEqual(item.currency, currency, "\(item.name)'s money: \(describe(items))", file: file, line: line) }
    }

    // MARK: - H1 A US bank app with its chrome

    func checkH1(_ items: [Item]) {
        assertInvariant(items, charges: ["15.49", "2.99", "40.00", "17.99"], notNames: [
            "9:41", "Total Checking (...4821)", "Available balance", "Search transactions", "Pending", "Posted",
            "Nov 22, 2026", "Nov 20, 2026", "Nov 19, 2026", "Nov 15, 2026", "Nov 14, 2026",
            "Accounts", "Pay & Transfer", "Plan & Track", "More"])
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 22), items)
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 14), items)
        let apple = items.first { $0.name.lowercased().hasPrefix("apple") }
        assertRow(apple, "2.99", day(2026, 11, 20), noDoubt: false, items)
        if let apple {
            XCTAssertNil(apple.name.range(of: "[0-9]{3}", options: .regularExpression), "no phone number in \(apple.name)")
            XCTAssertFalse(apple.name.lowercased().split(whereSeparator: { !$0.isLetter }).contains("ca"), "no \"CA\" in \(apple.name)")
        }
        assertIfShown(items, ["zelle", "john smith"], at: "40.00")
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testH1USBankWithItsChrome() { checkH1(parse(StatementHoldout.usBankWithChrome, "USD", label: "H1")) }
    func testLiveH1USBankWithItsChrome() async throws { checkH1(try await scan(StatementHoldout.usBankWithChrome, "USD", label: "H1")) }

    // MARK: - H2 A UK bank app

    func checkH2(_ items: [Item]) {
        assertInvariant(items, charges: ["11.99", "23.40", "7.99", "2.80"], notNames: [
            "Search", "All", "Money in", "Money out", "Saturday 21 November", "Friday 20 November",
            "Entertainment", "Groceries", "Transport", "Income"])
        let spotify = named(items, "Spotify")
        assertRow(spotify, "11.99", day(2026, 11, 21), currency: "GBP", items)
        XCTAssertEqual(spotify?.currencyAssumed, false, "a written £ is read, not assumed")
        assertRow(containing(items, "Disney"), "7.99", day(2026, 11, 20), items)
        assertIfShown(items, ["tesco"], at: "23.40")
        assertIfShown(items, ["tfl"], at: "2.80")
        XCTAssertNil(containing(items, "acme"), describe(items))
    }

    func testH2UKBankApp() { checkH2(parse(StatementHoldout.ukBankApp, "GBP", label: "H2")) }
    func testLiveH2UKBankApp() async throws { checkH2(try await scan(StatementHoldout.ukBankApp, "GBP", label: "H2")) }

    // MARK: - H3 A card app: charges unsigned, the payment negative

    func checkH3(_ items: [Item]) {
        assertInvariant(items, charges: ["20.00", "59.99", "14.99", "18.32"], notNames: [
            "Recent activity", "Nov 20", "Nov 18", "Nov 17", "Nov 16", "Nov 15"])
        assertRow(containing(items, "ChatGPT", "OpenAI"), "20.00", day(2026, 11, 20), items)
        assertRow(containing(items, "Adobe"), "59.99", day(2026, 11, 18), items)
        let prime = containing(items, "Prime")
        assertRow(prime, "14.99", day(2026, 11, 17), items)
        XCTAssertFalse(prime?.name.contains("2K4LL8YH3") ?? false, "no reference in \(prime?.name ?? "")")
        assertIfShown(items, ["uber"], at: "18.32")
        XCTAssertNil(containing(items, "payment", "thank"), describe(items))
    }

    func testH3CardApp() { checkH3(parse(StatementHoldout.cardApp, "USD", label: "H3")) }
    func testLiveH3CardApp() async throws { checkH3(try await scan(StatementHoldout.cardApp, "USD", label: "H3")) }

    // MARK: - H4 A UK statement page: day-first dates

    func checkH4(_ items: [Item]) {
        assertInvariant(items, charges: ["10.99", "34.20", "46.00", "950.00"], notNames: [
            "Your transactions", "Date", "Description", "Money out", "Money in", "Balance"])
        assertRow(named(items, "Netflix"), "10.99", day(2026, 11, 2), currency: "GBP", items)
        let sky = containing(items, "Sky")
        assertRow(sky, "46.00", day(2026, 11, 9), items)
        XCTAssertFalse(sky?.name.split(separator: " ").contains("DD") ?? false, "no \"DD\" in \(sky?.name ?? "")")
        assertIfShown(items, ["tesco"], at: "34.20")
        assertIfShown(items, ["rent", "landlord"], at: "950.00", eitherSection: true)
        XCTAssertNil(containing(items, "acme"), describe(items))
    }

    func testH4UKStatementPage() { checkH4(parse(StatementHoldout.ukStatementPage, "GBP", label: "H4")) }
    func testLiveH4UKStatementPage() async throws { checkH4(try await scan(StatementHoldout.ukStatementPage, "GBP", label: "H4")) }

    // MARK: - H5 An Australian bank app

    func checkH5(_ items: [Item]) {
        assertInvariant(items, charges: ["13.99", "18.99", "86.40", "112.35"], notNames: ["Mon 16 Nov", "Sun 15 Nov"])
        assertRow(named(items, "Spotify"), "13.99", day(2026, 11, 16), currency: "AUD", items)
        assertRow(named(items, "Netflix"), "18.99", day(2026, 11, 16), items)
        let health = containing(items, "AHM")
        assertRow(health, "112.35", day(2026, 11, 15), noDoubt: false, items)
        XCTAssertFalse(health?.name.contains("123456") ?? false, "no reference in \(health?.name ?? "")")
        XCTAssertFalse(health?.name.lowercased().contains("direct debit") ?? false, "no \"Direct Debit\" in \(health?.name ?? "")")
        assertIfShown(items, ["woolworths"], at: "86.40")
        XCTAssertFalse(items.first { $0.amount == Decimal(string: "86.40") }?.name.contains("1234") ?? false, describe(items))
        XCTAssertNil(containing(items, "salary", "acme", "pending"), describe(items))
    }

    func testH5AustralianBankApp() { checkH5(parse(StatementHoldout.australianBankApp, "AUD", label: "H5")) }
    func testLiveH5AustralianBankApp() async throws { checkH5(try await scan(StatementHoldout.australianBankApp, "AUD", label: "H5")) }

    // MARK: - H6 A Japanese card statement

    func checkH6(_ items: [Item]) {
        assertInvariant(items, charges: ["1490", "980", "648", "600"], notNames: ["ご利用明細"])
        assertRow(named(items, "Netflix"), "1490", day(2026, 11, 20), currency: "JPY", items)
        assertRow(named(items, "Spotify"), "980", day(2026, 11, 18), noDoubt: false, items)
        assertRow(containing(items, "Prime"), "600", day(2026, 11, 10), noDoubt: false, items)
        assertIfShown(items, ["セブン"], at: "648")
    }

    func testH6JapaneseCardStatement() { checkH6(parse(StatementHoldout.japaneseCardStatement, "JPY", label: "H6")) }
    func testLiveH6JapaneseCardStatement() async throws {
        checkH6(try await scan(StatementHoldout.japaneseCardStatement, "JPY", label: "H6"))
    }

    // MARK: - H7 A Mexican bank app

    func checkH7(_ items: [Item]) {
        assertInvariant(items, charges: ["219.00", "129.00", "600.00", "1500.00"], notNames: ["Movimientos", "20 nov", "19 nov"])
        assertRow(named(items, "Netflix"), "219.00", day(2026, 11, 20), currency: "MXN", items)
        assertRow(named(items, "Spotify"), "129.00", day(2026, 11, 20), items)
        assertIfShown(items, ["oxxo"], at: "600.00")
        assertIfShown(items, ["spei", "juan perez"], at: "1500.00")
        XCTAssertNil(containing(items, "nomina", "nómina"), describe(items))
    }

    func testH7MexicanBankApp() { checkH7(parse(StatementHoldout.mexicanBankApp, "MXN", label: "H7")) }
    func testLiveH7MexicanBankApp() async throws { checkH7(try await scan(StatementHoldout.mexicanBankApp, "MXN", label: "H7")) }

    // MARK: - H8 A fintech app: a real minus sign, times, a foreign amount under a row

    func checkH8(_ items: [Item]) {
        assertInvariant(items, charges: ["11.99", "15.72", "8.40"], notNames: [
            "20 Nov, 09:14", "19 Nov, 18:02 · $20.00", "18 Nov, 23:51", "18 Nov, 08:00"])
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), currency: "GBP", items)
        assertRow(named(items, "ChatGPT"), "15.72", day(2026, 11, 19), currency: "GBP", items)
        assertIfShown(items, ["uber"], at: "8.40")
        XCTAssertNil(containing(items, "top-up", "top up"), describe(items))
    }

    func testH8FintechApp() { checkH8(parse(StatementHoldout.fintechApp, "GBP", label: "H8")) }
    func testLiveH8FintechApp() async throws { checkH8(try await scan(StatementHoldout.fintechApp, "GBP", label: "H8")) }

    // MARK: - H9 A bank's upcoming payments

    func checkH9(_ items: [Item]) {
        assertInvariant(items, charges: ["15.49", "11.99", "142.00", "480.00"], notNames: [
            "Upcoming payments", "Due Dec 19 · Monthly", "Due Dec 5 · Monthly", "Due Dec 1 · Monthly", "Due Jan 4 · Yearly"])
        let netflix = named(items, "Netflix")
        assertRow(netflix, "15.49", day(2026, 12, 19), items)
        XCTAssertEqual(netflix?.frequency, .monthly, describe(items))
        XCTAssertEqual(netflix?.periodAssumed, false, "the screen says monthly: \(describe(items))")
        XCTAssertEqual(netflix?.seenOn, [], "a due date is not a charge that was seen: \(describe(items))")
        assertRow(named(items, "Spotify"), "11.99", day(2026, 12, 5), noDoubt: false, items)
        let insurance = named(items, "Car insurance")
        assertRow(insurance, "142.00", day(2026, 12, 1), noDoubt: false, items)
        XCTAssertEqual(insurance?.frequency, .monthly, describe(items))
        let gym = named(items, "Gym membership")
        assertRow(gym, "480.00", day(2027, 1, 4), noDoubt: false, items)
        XCTAssertEqual(gym?.frequency, .yearly, describe(items))
        XCTAssertEqual(gym?.periodAssumed, false, "the screen says yearly: \(describe(items))")
        if let netflix {
            let line = ScreenshotImportSupport.detailLine(for: netflix, existing: nil, fillsDate: false, updatesPrice: false,
                                                          keptForLater: false, now: now).map(plain) ?? ""
            XCTAssertTrue(line.contains(plain(L10n.string("Renews \(L10n.day(day(2026, 12, 19)))"))), "Netflix's line: \(line)")
            XCTAssertFalse(line.contains("Last charged"), "Netflix's line: \(line)")
            XCTAssertFalse(line.contains(L10n.string("Counted as monthly")), "Netflix's line: \(line)")
        }
    }

    /// Without the no-break spaces that keep a date or a fact on one line.
    func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func testH9UpcomingPayments() { checkH9(parse(StatementHoldout.upcomingPayments, "USD", label: "H9")) }
    func testLiveH9UpcomingPayments() async throws { checkH9(try await scan(StatementHoldout.upcomingPayments, "USD", label: "H9")) }

    // MARK: - H10 A wallet's activity: status words, a person, a refund

    func checkH10(_ items: [Item]) {
        assertInvariant(items, charges: ["15.49", "11.99", "84.00"], notNames: [
            "Activity", "Nov 19 . Automatic Payment", "Nov 17 . Payment", "Nov 16 . Money Received", "Nov 12 . Refund",
            "Automatic Payment", "Payment", "Money Received", "Refund"])
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 19), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 19), items)
        assertIfShown(items, ["ebay", "sneakerhub"], at: "84.00")
        XCTAssertNil(containing(items, "john smith", "adobe"), describe(items))
    }

    func testH10WalletActivity() { checkH10(parse(StatementHoldout.walletActivity, "USD", label: "H10")) }
    func testLiveH10WalletActivity() async throws { checkH10(try await scan(StatementHoldout.walletActivity, "USD", label: "H10")) }

    // MARK: - The second held-out batch

    /// Whether a name holds any of these words, in any case.
    func holds(_ item: Item?, _ words: String...) -> Bool {
        guard let name = item?.name.lowercased() else { return false }
        return words.contains { name.contains($0.lowercased()) }
    }

    /// Whether a name has this word on its own, in any case ("ACH", not the "ach" in "Spinach").
    func hasWord(_ item: Item?, _ word: String) -> Bool {
        item?.name.lowercased().split(whereSeparator: { !$0.isLetter }).contains { $0 == word.lowercased() } ?? false
    }

    // MARK: B1 A German statement table

    func checkB1(_ items: [Item]) {
        assertInvariant(items, charges: ["13.99", "42.10", "10.99", "780.00"], notNames: [
            "Kontoauszug", "Buchungstag", "Verwendungszweck", "Betrag (EUR)"])
        let netflix = containing(items, "Netflix")
        assertRow(netflix, "13.99", day(2026, 11, 2), currency: "EUR", items)
        XCTAssertFalse(holds(netflix, "SEPA", "Lastschrift"), "the bank's words in \(netflix?.name ?? "")")
        let spotify = containing(items, "Spotify")
        assertRow(spotify, "10.99", day(2026, 11, 6), items)
        XCTAssertFalse(holds(spotify, "Lastschrift"), "the bank's words in \(spotify?.name ?? "")")
        assertIfShown(items, ["rewe"], at: "42.10", orBill: true)
        assertIfShown(items, ["miete", "mustermann"], at: "780.00", orBill: true)
        XCTAssertNil(containing(items, "gehalt", "acme"), describe(items))
    }

    func testB1GermanStatementTable() { checkB1(parse(StatementHoldout.germanStatementTable, "EUR", label: "B1")) }
    func testLiveB1GermanStatementTable() async throws {
        checkB1(try await scan(StatementHoldout.germanStatementTable, "EUR", label: "B1"))
    }

    // MARK: B2 A French statement: days without a year, debits and credits

    func checkB2(_ items: [Item]) {
        assertInvariant(items, charges: ["13.49", "27.80", "11.99", "64.00"], notNames: ["Relevé de compte", "Date", "Libellé", "Débit", "Crédit"])
        assertRow(containing(items, "Netflix"), "13.49", day(2026, 11, 2), currency: "EUR", items)
        assertRow(containing(items, "Deezer"), "11.99", day(2026, 11, 10), items)
        assertIfShown(items, ["carrefour"], at: "27.80", orBill: true)
        if let carrefour = containing(items, "Carrefour") {
            XCTAssertTrue([day(2026, 11, 5), day(2026, 11, 3)].contains(carrefour.renewalDate), "Carrefour's day: \(describe(items))")
            XCTAssertFalse(carrefour.name.contains("03/11"), carrefour.name)
            XCTAssertFalse(carrefour.name.lowercased().hasPrefix("cb"), carrefour.name)
        }
        assertIfShown(items, ["edf"], at: "64.00", orBill: true)
        XCTAssertNil(containing(items, "acme", "salaire"), describe(items))
    }

    func testB2FrenchStatementTable() { checkB2(parse(StatementHoldout.frenchStatementTable, "EUR", label: "B2")) }
    func testLiveB2FrenchStatementTable() async throws {
        checkB2(try await scan(StatementHoldout.frenchStatementTable, "EUR", label: "B2"))
    }

    // MARK: B3 A US bank: the day first, money out in parentheses

    func checkB3(_ items: [Item]) {
        assertInvariant(items, charges: ["15.99", "212.47", "30.00", "44.00"], notNames: [
            "Transactions", "Nov 21", "Nov 20", "Nov 19", "Nov 18", "Nov 17"])
        assertRow(containing(items, "HBO", "Max"), "15.99", day(2026, 11, 21), items)
        assertRow(containing(items, "Peloton"), "44.00", day(2026, 11, 17), items)
        assertIfShown(items, ["costco"], at: "212.47", orBill: true)
        XCTAssertFalse(containing(items, "costco")?.name.contains("#0482") ?? false, describe(items))
        assertIfShown(items, ["venmo"], at: "30.00", orBill: true)
        XCTAssertFalse(containing(items, "venmo")?.name.contains("1029384756") ?? false, describe(items))
        XCTAssertNil(containing(items, "deposit", "acme"), describe(items))
    }

    func testB3USParenthesesFeed() { checkB3(parse(StatementHoldout.usParenthesesFeed, "USD", label: "B3")) }
    func testLiveB3USParenthesesFeed() async throws { checkB3(try await scan(StatementHoldout.usParenthesesFeed, "USD", label: "B3")) }

    // MARK: B4 An Indian bank app

    func checkB4(_ items: [Item]) {
        assertInvariant(items, charges: ["649.00", "412.00", "119.00", "5000.00"], notNames: [
            "Recent transactions", "22 Nov 2026", "20 Nov 2026"])
        let netflix = containing(items, "Netflix")
        assertRow(netflix, "649.00", day(2026, 11, 22), currency: "INR", items)
        XCTAssertFalse(holds(netflix, "UPI", "@", "icici"), "the bank's words in \(netflix?.name ?? "")")
        let spotify = containing(items, "Spotify")
        assertRow(spotify, "119.00", day(2026, 11, 20), items)
        XCTAssertFalse(hasWord(spotify, "ACH"), "the bank's words in \(spotify?.name ?? "")")
        assertIfShown(items, ["swiggy"], at: "412.00", orBill: true)
        XCTAssertFalse(holds(containing(items, "swiggy"), "@ybl"), describe(items))
        assertIfShown(items, ["atm", "mg road"], at: "5000.00", orBill: true)
        XCTAssertNil(containing(items, "salary", "acme"), describe(items))
    }

    func testB4IndianBankApp() { checkB4(parse(StatementHoldout.indianBankApp, "INR", label: "B4")) }

    /// B4 as Vision read it on 2026-11-28: every rupee sign came back as something else ("$", "S", "₴", "·"). The marks
    /// disagree and some are no money's mark, so the amounts are the reader's rupees. One "S" among a page of "$" is not that.
    func testB4AsVisionReadItIsInRupeesAndOneMisreadDollarIsNot() {
        let read = StatementHoldout.indianBankApp.inks.map { ink -> StatementInk in
            let misread = ["₹649.00 Dr": "$649.00 Dr", "₹412.00 Dr": "S412.00 Dr", "₹1,25,000.00 Cr": "₴1,25,000.00 Cr",
                           "₹119.00 Dr": "$119.00 Dr", "₹5,000.00 Dr": "·5,000.00 Dr"][ink.text]
            return StatementInk(misread ?? ink.text, x: ink.x, y: ink.y, size: ink.size, right: ink.right, muted: ink.muted, bold: ink.bold)
        }
        checkB4(parse(StatementShot(inks: read), "INR", label: "B4 as Vision read it"))
        let dollars = parse(StatementShot(inks: [
            StatementInk("NETFLIX.COM", y: 200, bold: true), StatementInk("$15.49", y: 200, right: true),
            StatementInk("SPOTIFY USA", y: 300, bold: true), StatementInk("$11.99", y: 300, right: true),
            StatementInk("STARBUCKS", y: 400, bold: true), StatementInk("S5.25", y: 400, right: true),
            StatementInk("HULU", y: 500, bold: true), StatementInk("$17.99", y: 500, right: true),
        ]), "EUR", label: "one misread S")
        XCTAssertEqual(named(dollars, "Netflix")?.currency, "USD", "a page of $ with one S is still dollars: \(describe(dollars))")
    }
    func testLiveB4IndianBankApp() async throws { checkB4(try await scan(StatementHoldout.indianBankApp, "INR", label: "B4")) }

    // MARK: B5 An Arabic bank app, right to left

    func checkB5(_ items: [Item]) {
        assertInvariant(items, charges: ["49.00", "29.00", "230.50"], notNames: ["العمليات", "٢٠ نوفمبر ٢٠٢٦", "١٩ نوفمبر ٢٠٢٦"])
        let netflix = named(items, "Netflix")
        assertRow(netflix, "49.00", day(2026, 11, 20), currency: "SAR", items)
        XCTAssertEqual(netflix?.currencyAssumed, false, "ر.س is written: \(describe(items))")
        assertRow(containing(items, "شاهد", "Shahid"), "29.00", day(2026, 11, 20), noDoubt: false, items)
        assertIfShown(items, ["هايبر", "بنده"], at: "230.50", orBill: true)
        XCTAssertNil(containing(items, "راتب", "أكمي"), describe(items))
    }

    func testB5ArabicBankApp() { checkB5(parse(StatementHoldout.arabicBankApp, "SAR", label: "B5")) }
    func testLiveB5ArabicBankApp() async throws { checkB5(try await scan(StatementHoldout.arabicBankApp, "SAR", label: "B5")) }

    // MARK: B6 A price rise and a weekly charge on one screen

    func checkB6(_ items: [Item]) {
        assertInvariant(items, charges: ["17.99", "7.99", "69.93", "15.49"], notNames: [
            "Nov 20, 2026", "Nov 13, 2026", "Nov 6, 2026", "Oct 30, 2026", "Oct 20, 2026"])
        let netflix = items.filter { holds($0, "Netflix") }
        XCTAssertEqual(netflix.count, 1, "Netflix once: \(describe(items))")
        XCTAssertEqual(netflix.first?.amount, Decimal(string: "17.99"), "the latest charge: \(describe(items))")
        XCTAssertEqual(netflix.first?.seenOn.sorted(), [day(2026, 10, 20), day(2026, 11, 20)], describe(items))
        XCTAssertEqual(netflix.first?.frequency, .monthly, describe(items))
        XCTAssertEqual(netflix.first?.periodAssumed, false, "a month between its charges: \(describe(items))")
        XCTAssertNil(netflix.first?.doubt, describe(items))
        let apron = items.filter { holds($0, "Blue Apron") }
        XCTAssertEqual(apron.count, 1, "Blue Apron once: \(describe(items))")
        XCTAssertEqual(apron.first?.amount, Decimal(string: "69.93"), describe(items))
        XCTAssertEqual(apron.first?.frequency, .weekly, describe(items))
        XCTAssertEqual(apron.first?.periodAssumed, false, describe(items))
        XCTAssertEqual(apron.first?.seenOn.count, 3, describe(items))
        XCTAssertNil(apron.first?.doubt, describe(items))
        assertRow(containing(items, "Crunchyroll"), "7.99", day(2026, 11, 13), items)
    }

    func testB6PriceRiseAndWeekly() { checkB6(parse(StatementHoldout.priceRiseAndWeekly, "USD", label: "B6")) }
    func testLiveB6PriceRiseAndWeekly() async throws { checkB6(try await scan(StatementHoldout.priceRiseAndWeekly, "USD", label: "B6")) }

    // MARK: - The third held-out batch

    func at(_ items: [Item], _ amount: String) -> Item? { items.first { $0.amount == Decimal(string: amount) } }

    // MARK: C1 A Spanish bank app

    func checkC1(_ items: [Item]) {
        assertInvariant(items, charges: ["12.99", "54.30", "10.99", "20.00"], notNames: ["Movimientos", "Hoy", "Ayer"])
        let netflix = containing(items, "Netflix")
        assertRow(netflix, "12.99", day(2026, 11, 23), currency: "EUR", items)
        XCTAssertFalse(holds(netflix, "Recibo"), "the bank's words in \(netflix?.name ?? "")")
        let spotify = containing(items, "Spotify")
        assertRow(spotify, "10.99", day(2026, 11, 22), items)
        XCTAssertFalse(holds(spotify, "Adeudo"), "the bank's words in \(spotify?.name ?? "")")
        assertIfShown(items, ["mercadona"], at: "54.30", orBill: true)
        assertIfShown(items, ["bizum", "maria"], at: "20.00", orBill: true)
        XCTAssertNil(containing(items, "nomina", "nómina", "acme"), describe(items))
    }

    func testC1SpanishBankApp() { checkC1(parse(StatementHoldout.spanishBankApp, "EUR", label: "C1")) }
    func testLiveC1SpanishBankApp() async throws { checkC1(try await scan(StatementHoldout.spanishBankApp, "EUR", label: "C1")) }

    // MARK: C2 A Japanese bank's account activity

    func checkC2(_ items: [Item]) {
        assertInvariant(items, charges: ["1490", "10000", "980", "600"], notNames: ["入出金明細", "11月20日", "11月18日"])
        assertRow(at(items, "1490"), "1490", day(2026, 11, 20), noDoubt: false, currency: "JPY", items)
        assertRow(containing(items, "Spotify"), "980", day(2026, 11, 18), items)
        assertRow(at(items, "600"), "600", day(2026, 11, 18), noDoubt: false, items)
        assertIfShown(items, ["atm", "セブン"], at: "10000", orBill: true)
        XCTAssertNil(containing(items, "給与", "アクメ"), describe(items))
    }

    func testC2JapaneseBankActivity() { checkC2(parse(StatementHoldout.japaneseBankActivity, "JPY", label: "C2")) }
    func testLiveC2JapaneseBankActivity() async throws {
        checkC2(try await scan(StatementHoldout.japaneseBankActivity, "JPY", label: "C2"))
    }

    // MARK: C3 A UK card's transactions

    func checkC3(_ items: [Item]) {
        assertInvariant(items, charges: ["8.99", "9.99", "31.75", "7.99"], notNames: ["Recent transactions", "Date", "Description", "Amount"])
        let prime = containing(items, "Prime")
        assertRow(prime, "8.99", day(2026, 11, 21), currency: "GBP", items)
        XCTAssertFalse(holds(prime, "AB12CD3"), "the reference in \(prime?.name ?? "")")
        assertRow(items.first { $0.name.uppercased().hasPrefix("NOW") }, "9.99", day(2026, 11, 20), items)
        let audible = containing(items, "Audible")
        assertRow(audible, "7.99", day(2026, 11, 15), items)
        XCTAssertFalse(holds(audible, "ADBL"), "the bank's words in \(audible?.name ?? "")")
        assertIfShown(items, ["tesco"], at: "31.75", orBill: true)
        XCTAssertFalse(holds(containing(items, "tesco"), "2041"), describe(items))
        XCTAssertNil(containing(items, "payment", "thank"), describe(items))
    }

    func testC3UKCardTable() { checkC3(parse(StatementHoldout.ukCardTable, "GBP", label: "C3")) }
    func testLiveC3UKCardTable() async throws { checkC3(try await scan(StatementHoldout.ukCardTable, "GBP", label: "C3")) }

    // MARK: C4 A Canadian bank app

    func checkC4(_ items: [Item]) {
        assertInvariant(items, charges: ["85.00", "16.49", "4.87", "34.99"], notNames: ["Chequing 1234-567", "Nov 20", "Nov 19", "Nov 18"])
        let netflix = containing(items, "Netflix")
        assertRow(netflix, "16.49", day(2026, 11, 20), currency: "CAD", items)
        XCTAssertFalse(holds(netflix, "Misc"), "the bank's words in \(netflix?.name ?? "")")
        let gym = containing(items, "GoodLife")
        assertRow(gym, "34.99", day(2026, 11, 18), items)
        XCTAssertFalse(holds(gym, "Preauthorized"), "the bank's words in \(gym?.name ?? "")")
        let rogers = containing(items, "Rogers")
        assertRow(rogers, "85.00", day(2026, 11, 20), noDoubt: false, items)
        XCTAssertFalse(holds(rogers, "Preauthorized"), "the bank's words in \(rogers?.name ?? "")")
        assertIfShown(items, ["hortons"], at: "4.87", orBill: true)
        let coffee = containing(items, "hortons")
        XCTAssertFalse(holds(coffee, "#1234") || hasWord(coffee, "POS"), describe(items))
        XCTAssertNil(containing(items, "transfer", "jane", "doe", "chequing"), describe(items))
    }

    func testC4CanadianBankApp() { checkC4(parse(StatementHoldout.canadianBankApp, "CAD", label: "C4")) }
    func testLiveC4CanadianBankApp() async throws { checkC4(try await scan(StatementHoldout.canadianBankApp, "CAD", label: "C4")) }

    // MARK: C5 A German bank's standing orders and direct debits

    func checkC5(_ items: [Item]) {
        assertInvariant(items, charges: ["13.99", "10.99", "54.00"], notNames: [
            "Daueraufträge & Lastschriften", "Monatlich · Nächste Abbuchung 02.12.2026", "Monatlich · Nächste Abbuchung 06.12.2026",
            "Jährlich · Nächste Abbuchung 15.01.2027"])
        let netflix = named(items, "Netflix")
        assertRow(netflix, "13.99", day(2026, 12, 2), currency: "EUR", items)
        XCTAssertEqual(netflix?.frequency, .monthly, describe(items))
        XCTAssertEqual(netflix?.periodAssumed, false, describe(items))
        XCTAssertEqual(netflix?.seenOn, [], "a day still to come is not a charge that was seen: \(describe(items))")
        let spotify = named(items, "Spotify")
        assertRow(spotify, "10.99", day(2026, 12, 6), noDoubt: false, items)
        XCTAssertEqual(spotify?.frequency, .monthly, describe(items))
        let adac = containing(items, "ADAC")
        assertRow(adac, "54.00", day(2027, 1, 15), noDoubt: false, items)
        XCTAssertEqual(adac?.frequency, .yearly, describe(items))
        XCTAssertEqual(adac?.periodAssumed, false, describe(items))
    }

    func testC5GermanStandingOrders() { checkC5(parse(StatementHoldout.germanStandingOrders, "EUR", label: "C5")) }
    func testLiveC5GermanStandingOrders() async throws {
        checkC5(try await scan(StatementHoldout.germanStandingOrders, "EUR", label: "C5"))
    }

    // MARK: C6 A US bank app that marks nothing

    func checkC6(_ items: [Item]) {
        assertInvariant(items, charges: ["13.99", "7.99", "64.12"], notNames: ["Nov 21, 2026", "Nov 20, 2026", "Nov 19, 2026"])
        assertRow(containing(items, "YouTube Premium"), "13.99", day(2026, 11, 21), items)
        assertRow(containing(items, "Disney"), "7.99", day(2026, 11, 19), items)
        assertIfShown(items, ["whole", "wholefds"], at: "64.12", orBill: true)
        XCTAssertFalse(holds(containing(items, "whole"), "10234"), describe(items))
        XCTAssertNil(containing(items, "deposit", "interest"), describe(items))
    }

    func testC6UnmarkedUSFeed() { checkC6(parse(StatementHoldout.unmarkedUSFeed, "USD", label: "C6")) }
    func testLiveC6UnmarkedUSFeed() async throws { checkC6(try await scan(StatementHoldout.unmarkedUSFeed, "USD", label: "C6")) }

    // MARK: - The fourth held-out batch

    /// The fourth batch's invariant on top of the others: every amount is a listed charge in its listed money, and nothing
    /// shown is dated after today.
    func assertCharges(_ items: [Item], _ charges: [(String, String)], notNames: [String], rowNames: [String] = [],
                               file: StaticString = #filePath, line: UInt = #line) {
        assertInvariant(items, charges: charges.map(\.0), notNames: notNames, rowNames: rowNames, file: file, line: line)
        for item in items {
            if let amount = item.amount {
                XCTAssertTrue(charges.contains { Decimal(string: $0.0) == amount && $0.1 == item.currency },
                              "\(item.name) shows \(amount) \(item.currency): \(describe(items))", file: file, line: line)
            }
            XCTAssertFalse(item.renewalDate.map { $0 > now } == true || item.seenOn.contains { $0 > now },
                           "\(item.name) is dated after today: \(describe(items))", file: file, line: line)
        }
    }

    func checkD1(_ items: [Item]) {
        assertCharges(items, [("15.99", "USD"), ("41.20", "USD"), ("126.40", "USD"), ("17.00", "USD")],
                      notNames: ["Share Draft 0001", "11/21/2026", "11/20/2026", "11/13/2026"])
        assertRow(named(items, "Paramount+"), "15.99", day(2026, 11, 21), currency: "USD", items)
        let geico = containing(items, "Geico")
        assertRow(geico, "126.40", day(2026, 11, 20), noDoubt: false, items)
        XCTAssertFalse(hasWord(geico, "ACH"), "the bank's words in \(geico?.name ?? "")")
        assertRow(containing(items, "NYT", "Times"), "17.00", day(2026, 11, 13), noDoubt: false, items)
        assertIfShown(items, ["shell"], at: "41.20", orBill: true)
        let shell = containing(items, "shell")
        XCTAssertFalse(holds(shell, "57444", "Debit Card"), describe(items))
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testD1CreditUnion() { checkD1(parse(StatementHoldout.creditUnion, "USD", label: "D1")) }
    func testLiveD1CreditUnion() async throws { checkD1(try await scan(StatementHoldout.creditUnion, "USD", label: "D1")) }

    func checkD2(_ items: [Item]) {
        assertCharges(items, [("10.99", "GBP"), ("4.75", "GBP"), ("22.00", "GBP"), ("14.99", "GBP")], notNames: [
            "Today", "Yesterday", "Sat 21 Nov", "Direct Debit · Ref NETFLIX.COM", "Contactless", "Direct Debit · Ref 7001234567",
            "Faster payment · Ref rent share", "Card subscription"],
            rowNames: ["Netflix", "Pret A Manger", "Vodafone Ltd", "Jane Doe", "Xbox Game Pass Ultimate"])
        XCTAssertEqual(items.filter { holds($0, "Netflix") }.count, 1, "Netflix once: \(describe(items))")
        assertRow(named(items, "Netflix"), "10.99", day(2026, 11, 23), currency: "GBP", items)
        assertRow(containing(items, "Vodafone"), "22.00", day(2026, 11, 22), noDoubt: false, items)
        assertRow(containing(items, "Game Pass"), "14.99", day(2026, 11, 21), items)
        assertIfShown(items, ["pret"], at: "4.75", orBill: true)
        XCTAssertNil(containing(items, "jane", "doe"), describe(items))
    }

    func testD2UKAppWithReferences() { checkD2(parse(StatementHoldout.ukAppWithReferences, "GBP", label: "D2")) }
    func testLiveD2UKAppWithReferences() async throws {
        checkD2(try await scan(StatementHoldout.ukAppWithReferences, "GBP", label: "D2"))
    }

    func checkD3(_ items: [Item]) {
        assertCharges(items, [("13.49", "EUR"), ("19.99", "EUR"), ("6.40", "EUR"), ("27.99", "EUR")], notNames: [
            "Opérations", "Aujourd'hui", "Hier", "21 novembre", "Paiement par carte", "Prélèvement", "Virement reçu"])
        assertRow(named(items, "Netflix"), "13.49", day(2026, 11, 23), currency: "EUR", items)
        let free = containing(items, "Free")
        assertRow(free, "19.99", day(2026, 11, 22), items)
        XCTAssertFalse(holds(free, "PRLV"), "the bank's words in \(free?.name ?? "")")
        assertRow(containing(items, "Canal"), "27.99", day(2026, 11, 21), items)
        assertIfShown(items, ["boulangerie", "paul"], at: "6.40", orBill: true)
        XCTAssertNil(containing(items, "virement", "dupont"), describe(items))
    }

    func testD3FrenchAppWithKinds() { checkD3(parse(StatementHoldout.frenchAppWithKinds, "EUR", label: "D3")) }
    func testLiveD3FrenchAppWithKinds() async throws { checkD3(try await scan(StatementHoldout.frenchAppWithKinds, "EUR", label: "D3")) }

    func checkD4(_ items: [Item]) {
        assertCharges(items, [("11.99", "USD"), ("24.99", "EUR"), ("18.40", "GBP")], notNames: [
            "Transactions", "20 Nov · Card payment", "19 Nov · Card payment", "18 Nov · Conversion"])
        let spotify = named(items, "Spotify")
        assertRow(spotify, "11.99", day(2026, 11, 20), currency: "USD", items)
        XCTAssertEqual(spotify?.currencyAssumed, false, "USD is written: \(describe(items))")
        assertRow(containing(items, "Adobe"), "24.99", day(2026, 11, 19), currency: "EUR", items)
        assertIfShown(items, ["deliveroo"], at: "18.40", orBill: true)
        XCTAssertNil(containing(items, "convert"), describe(items))
    }

    func testD4SeveralCurrencies() { checkD4(parse(StatementHoldout.severalCurrencies, "GBP", label: "D4")) }
    func testLiveD4SeveralCurrencies() async throws { checkD4(try await scan(StatementHoldout.severalCurrencies, "GBP", label: "D4")) }

    func checkD5(_ items: [Item]) {
        assertCharges(items, [("49.00", "SAR"), ("38.00", "SAR"), ("21.99", "SAR"), ("26.99", "SAR")],
                      notNames: ["العمليات الأخيرة", "22 نوفمبر 2026", "20 نوفمبر 2026"])
        assertRow(named(items, "Netflix"), "49.00", day(2026, 11, 22), currency: "SAR", items)
        assertRow(named(items, "Spotify"), "21.99", day(2026, 11, 20), items)
        assertRow(named(items, "YouTube Premium"), "26.99", day(2026, 11, 20), items)
        assertIfShown(items, ["مطعم", "البيك"], at: "38.00", orBill: true)
        XCTAssertNil(containing(items, "topup", "top-up", "stc"), describe(items))
    }

    func testD5SaudiBankApp() { checkD5(parse(StatementHoldout.saudiBankApp, "SAR", label: "D5")) }
    func testLiveD5SaudiBankApp() async throws { checkD5(try await scan(StatementHoldout.saudiBankApp, "SAR", label: "D5")) }

    func checkD6(_ items: [Item]) {
        assertCharges(items, [("9.99", "USD"), ("119.88", "USD"), ("5.00", "USD"), ("23.10", "USD")],
                      notNames: ["Card activity", "Jan 3", "Dec 28", "Dec 12", "Nov 30"])
        assertRow(named(items, "iCloud+"), "9.99", day(2026, 1, 3), items)
        let dropbox = containing(items, "Dropbox")
        assertRow(dropbox, "119.88", day(2025, 12, 28), items)
        XCTAssertEqual(dropbox?.frequency, .yearly, describe(items))
        XCTAssertEqual(dropbox?.periodAssumed, false, "the row says annual: \(describe(items))")
        assertRow(at(items, "5.00"), "5.00", day(2025, 12, 12), noDoubt: false, items)
        assertIfShown(items, ["uber"], at: "23.10", orBill: true)
        if let uber = containing(items, "uber") { XCTAssertEqual(uber.renewalDate, day(2025, 11, 30), describe(items)) }
    }

    func testD6AcrossTheNewYear() { checkD6(parse(StatementHoldout.acrossTheNewYear, "USD", label: "D6")) }
    func testLiveD6AcrossTheNewYear() async throws { checkD6(try await scan(StatementHoldout.acrossTheNewYear, "USD", label: "D6")) }
}
