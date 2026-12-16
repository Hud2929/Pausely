import XCTest
@testable import Pausely

/// The fifth held-out batch (`StatementHoldout`, E1 to E6): screens as mainstream apps draw them, with balances, labels,
/// day totals, initials and tab bars around the rows. The same expectations at both levels, as in `ScreenshotHoldoutTests`.
extension ScreenshotHoldoutTests {

    // MARK: E1 A credit card's home screen

    func checkE1(_ items: [Item]) {
        assertCharges(items, [("11.99", "USD"), ("9.99", "USD"), ("48.17", "USD")], notNames: [
            "9:41", "Cash Rewards Card", "Total Balance", "Minimum Payment Due", "Payment Due Date", "Available Credit",
            "Recent Activity", "Pending", "Nov 22", "Nov 20", "Nov 19", "Nov 15", "Home", "Membership", "Offers", "Account"],
            rowNames: ["SPOTIFY USA", "APPLE.COM/BILL", "TRADER JOE S #552", "ONLINE PAYMENT - THANK YOU"])
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 22), items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("apple") }, "9.99", day(2026, 11, 20), noDoubt: false, items)
        assertIfShown(items, ["trader"], at: "48.17", orBill: true)
        XCTAssertFalse(holds(containing(items, "trader"), "#552"), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 15) }, "no row dated 15 Dec: \(describe(items))")
    }

    func testE1CreditCardHome() { checkE1(parse(StatementHoldout.creditCardHome, "USD", label: "E1")) }
    func testLiveE1CreditCardHome() async throws { checkE1(try await scan(StatementHoldout.creditCardHome, "USD", label: "E1")) }

    // MARK: E2 A UK bank app with initials and day totals

    func checkE2(_ items: [Item]) {
        assertCharges(items, [("10.99", "GBP"), ("5.99", "GBP"), ("24.99", "GBP"), ("20.01", "GBP")], notNames: [
            "9:41", "Personal Account", "Spent this month", "Left to spend", "Today", "Yesterday", "Direct Debit",
            "Home", "Trends", "Payments", "Help", "N", "T", "G", "J"],
            rowNames: ["Netflix", "Tesco", "Gym Group", "John Lewis"])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "10.99", day(2026, 11, 23), currency: "GBP", items)
        // Named as the catalog writes it since The Gym Group became a catalog row (2026-12-16), as Spotify's row is.
        assertRow(named(items, "The Gym Group"), "24.99", day(2026, 11, 22), items)
        assertIfShown(items, ["tesco"], at: "5.99", orBill: true)
        XCTAssertFalse(containing(items, "tesco")?.name.hasPrefix("T ") ?? false, describe(items))
        assertIfShown(items, ["john lewis"], at: "20.01", orBill: true)
    }

    func testE2UKAppWithInitials() { checkE2(parse(StatementHoldout.ukAppWithInitials, "GBP", label: "E2")) }
    func testLiveE2UKAppWithInitials() async throws { checkE2(try await scan(StatementHoldout.ukAppWithInitials, "GBP", label: "E2")) }

    // MARK: E3 A money app with the card's own currency under a charge

    func checkE3(_ items: [Item]) {
        assertCharges(items, [("11.99", "GBP"), ("15.72", "GBP"), ("32.10", "GBP")], notNames: [
            "Transactions", "20 Nov, 09:14", "19 Nov, 18:02", "18 Nov, 12:30", "15 Nov, 07:00", "See all"],
            rowNames: ["Spotify", "OpenAI", "Amazon", "Salary"])
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), currency: "GBP", items)
        assertRow(containing(items, "OpenAI", "ChatGPT"), "15.72", day(2026, 11, 19), noDoubt: false, currency: "GBP", items)
        assertIfShown(items, ["amazon"], at: "32.10", orBill: true)
        XCTAssertNil(containing(items, "salary"), describe(items))
    }

    func testE3MoneyAppForeignAmount() { checkE3(parse(StatementHoldout.moneyAppForeignAmount, "GBP", label: "E3")) }
    func testLiveE3MoneyAppForeignAmount() async throws {
        checkE3(try await scan(StatementHoldout.moneyAppForeignAmount, "GBP", label: "E3"))
    }

    // MARK: E4 A Canadian bank's account screen with cut-off names

    func checkE4(_ items: [Item]) {
        assertCharges(items, [("16.49", "CAD"), ("50.00", "CAD"), ("13.99", "CAD"), ("72.32", "CAD")], notNames: [
            "9:41", "Everyday Chequing", "Balance", "Available", "Overdraft limit", "Nov 21, 2026", "Nov 20, 2026", "Nov 19, 2026",
            "Accounts", "Transfers", "Bills", "More"],
            rowNames: ["NETFLIX.COM  86657\u{2026}", "SEND E-TFR ***Abc", "DISNEY PLUS  Burba\u{2026}", "PAYROLL DEPOSIT ACM\u{2026}",
                       "BELL MOBILITY  PRE-AU\u{2026}"])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "16.49", day(2026, 11, 21), currency: "CAD", items)
        assertRow(named(items, "Disney+"), "13.99", day(2026, 11, 20), items)
        let bell = containing(items, "Bell")
        assertRow(bell, "72.32", day(2026, 11, 19), noDoubt: false, items)
        XCTAssertFalse(holds(bell, "PRE-AU"), "the cut-off bank's words in \(bell?.name ?? "")")
        assertIfShown(items, ["e-tfr", "send"], at: "50.00", orBill: true)
        XCTAssertNil(containing(items, "payroll"), describe(items))
    }

    func testE4CanadianCutOffNames() { checkE4(parse(StatementHoldout.canadianCutOffNames, "CAD", label: "E4")) }
    func testLiveE4CanadianCutOffNames() async throws {
        checkE4(try await scan(StatementHoldout.canadianCutOffNames, "CAD", label: "E4"))
    }

    // MARK: E5 A US card's recent transactions

    func checkE5(_ items: [Item]) {
        assertCharges(items, [("17.99", "USD"), ("23.45", "USD"), ("15.00", "USD")], notNames: [
            "Rewards Card ...1234", "Current Balance", "Rewards", "Recent Transactions", "Nov 22", "Pending", "Nov 21", "Nov 20",
            "Nov 18", "View More Transactions"],
            rowNames: ["HULU", "AMZN Mktp US*2K4LL8YH3", "PLANET FIT CLUB FEE", "CARD AUTOPAY PYMT"])
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 22), items)
        assertIfShown(items, ["amazon", "amzn"], at: "23.45", orBill: true)
        if let amazon = at(items, "23.45") { XCTAssertEqual(amazon.name, "Amazon", describe(items)) }
        assertRow(containing(items, "Planet Fit"), "15.00", day(2026, 11, 20), noDoubt: false, items)
        XCTAssertNil(containing(items, "autopay", "pymt", "payment"), describe(items))
    }

    func testE5USCardRecent() { checkE5(parse(StatementHoldout.usCardRecent, "USD", label: "E5")) }
    func testLiveE5USCardRecent() async throws { checkE5(try await scan(StatementHoldout.usCardRecent, "USD", label: "E5")) }

    // MARK: E6 A German bank app with the account number above the list

    func checkE6(_ items: [Item]) {
        assertCharges(items, [("13.99", "EUR"), ("42.10", "EUR"), ("39.95", "EUR")], notNames: [
            "9:41", "Girokonto", "DE12 3456 7890 1234 5678 90", "Umsätze", "Suchen", "Vorgemerkt", "Gebucht", "Lastschrift",
            "Kartenzahlung · 21.11.", "Lastschrift · 20.11.", "Gutschrift · 15.11."],
            rowNames: ["NETFLIX INTERNATIONAL B.V.", "REWE Markt GmbH", "Telekom Deutschland GmbH", "Lohn/Gehalt ACME GmbH"])
        let netflix = named(items, "Netflix")
        XCTAssertEqual(netflix?.amount, Decimal(string: "13.99"), describe(items))
        XCTAssertNil(netflix?.doubt, describe(items))
        assertRow(containing(items, "Telekom"), "39.95", day(2026, 11, 20), items)
        assertIfShown(items, ["rewe"], at: "42.10", orBill: true)
        if let rewe = containing(items, "rewe") { XCTAssertEqual(rewe.renewalDate, day(2026, 11, 21), describe(items)) }
        XCTAssertNil(containing(items, "gehalt", "acme"), describe(items))
        // No date made from the account number: every row's day is its own, or none.
        for item in items {
            XCTAssertTrue([nil, day(2026, 11, 20), day(2026, 11, 21)].contains(item.renewalDate), "\(item.name)'s day: \(describe(items))")
        }
    }

    func testE6GermanAppWithIBAN() { checkE6(parse(StatementHoldout.germanAppWithIBAN, "EUR", label: "E6")) }
    func testLiveE6GermanAppWithIBAN() async throws { checkE6(try await scan(StatementHoldout.germanAppWithIBAN, "EUR", label: "E6")) }
}
