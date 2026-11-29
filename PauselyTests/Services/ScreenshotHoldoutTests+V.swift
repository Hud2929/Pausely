import XCTest
@testable import Pausely

/// The seventh held-out batch (`StatementHoldout`, V1 to V6): new screens of kinds met before. The same expectations at
/// both levels, as in `ScreenshotHoldoutTests`, and every shown row's date is held to the day its screen gives it.
extension ScreenshotHoldoutTests {

    /// Every shown row's date is the one its screen gives it, found by its amount (nil: the screen gives none).
    func assertDays(_ items: [Item], _ days: [String: Date?], file: StaticString = #filePath, line: UInt = #line) {
        for item in items {
            guard let amount = item.amount, let expected = days.first(where: { Decimal(string: $0.key) == amount })?.value else { continue }
            XCTAssertEqual(item.renewalDate, expected, "\(item.name)'s day: \(describe(items))", file: file, line: line)
        }
    }

    // MARK: V1 A US bank app, scrolled

    func checkV1(_ items: [Item]) {
        assertCharges(items, [("7.99", "USD"), ("6.25", "USD"), ("72.99", "USD"), ("45.00", "USD"), ("11.99", "USD")], notNames: [
            "9:41", "Everyday Checking", "Nov 20, 2026", "Nov 19, 2026", "Accounts", "Transfer", "Deposit", "More"],
            rowNames: ["CRUNCHYROLL *MEMBERSHIP", "SQ *BLUE BOTTLE COFFEE", "YOUTUBE TV", "VENMO PAYMENT 1029384756", "PARAMOUNT+"])
        assertDays(items, ["7.99": nil, "6.25": nil, "72.99": day(2026, 11, 20), "45.00": day(2026, 11, 20), "11.99": day(2026, 11, 19)])
        let crunchyroll = containing(items, "Crunchyroll")
        XCTAssertEqual(crunchyroll?.amount, Decimal(string: "7.99"), describe(items))
        XCTAssertNotNil(crunchyroll, "Crunchyroll must be shown: \(describe(items))")
        XCTAssertNil(crunchyroll?.renewalDate, describe(items))
        XCTAssertNil(crunchyroll?.doubt, describe(items))
        assertRow(named(items, "YouTube TV"), "72.99", day(2026, 11, 20), items)
        assertRow(named(items, "Paramount+"), "11.99", day(2026, 11, 19), items)
        assertIfShown(items, ["blue bottle"], at: "6.25", orBill: true)
        XCTAssertFalse(hasWord(containing(items, "blue bottle"), "sq"), describe(items))
        assertIfShown(items, ["venmo"], at: "45.00", orBill: true)
        XCTAssertFalse(holds(containing(items, "venmo"), "1029384756"), describe(items))
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testV1USBankScrolled() { checkV1(parse(StatementHoldout.usBankScrolled, "USD", label: "V1")) }
    func testLiveV1USBankScrolled() async throws { checkV1(try await scan(StatementHoldout.usBankScrolled, "USD", label: "V1")) }

    // MARK: V2 A UK app bank's feed with day totals

    func checkV2(_ items: [Item]) {
        assertCharges(items, [("4.99", "GBP"), ("18.50", "GBP"), ("7.99", "GBP"), ("15.99", "GBP"), ("11.99", "GBP"), ("4.00", "GBP")],
                      notNames: ["9:41", "Main account · 04-00-75", "Main account", "04-00-75", "Yesterday", "Saturday 21 November",
                                 "Friday 20 November", "Transfer to pot", "Apple Music · Subscription", "Salary", "Home", "Trends",
                                 "Payments", "Help"],
                      rowNames: ["Disney Plus", "Sainsbury's", "Holiday Pot", "Apple", "ACME LTD", "Spotify", "Greggs"])
        assertDays(items, ["4.99": day(2026, 11, 22), "18.50": day(2026, 11, 22), "7.99": day(2026, 11, 22), "15.99": day(2026, 11, 21),
                           "11.99": day(2026, 11, 20), "4.00": day(2026, 11, 20)])
        assertRow(named(items, "Disney+"), "4.99", day(2026, 11, 22), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), items)
        assertRow(containing(items, "Apple"), "15.99", day(2026, 11, 21), noDoubt: false, items)
        XCTAssertEqual(items.filter { $0.amount == Decimal(string: "15.99") }.count, 1, "shown once: \(describe(items))")
        assertIfShown(items, ["sainsbury"], at: "18.50", orBill: true)
        assertIfShown(items, ["greggs"], at: "4.00", orBill: true)
        assertIfShown(items, ["holiday"], at: "7.99", orBill: true)
        XCTAssertNil(containing(items, "salary", "acme"), describe(items))
        XCTAssertFalse(items.contains { ["yesterday", "saturday", "friday", "november"].contains(where: $0.name.lowercased().contains) },
                       "nothing named after a day: \(describe(items))")
    }

    func testV2UKFeedWithDayTotals() { checkV2(parse(StatementHoldout.ukFeedWithDayTotals, "GBP", label: "V2")) }
    func testLiveV2UKFeedWithDayTotals() async throws { checkV2(try await scan(StatementHoldout.ukFeedWithDayTotals, "GBP", label: "V2")) }

    // MARK: V3 An Australian bank app

    func checkV3(_ items: [Item]) {
        assertCharges(items, [("10.00", "AUD"), ("24.99", "AUD"), ("13.99", "AUD"), ("25.00", "AUD"), ("200.00", "AUD"), ("63.20", "AUD")],
                      notNames: ["9:41", "Smart Access", "Available", "Balance", "Pending", "Sun 22 Nov", "Sat 21 Nov"],
                      rowNames: ["BINGE SYDNEY AU", "UBER *EATS HELP.UBER.COM", "DISNEY PLUS Sydney AU", "Kayo Sports Sydney NSW",
                                 "Transfer to NetBank Saver", "Coles 0847 Marrickville NS", "Salary ACME PTY LTD"])
        assertDays(items, ["10.00": nil, "24.99": nil, "13.99": day(2026, 11, 22), "25.00": day(2026, 11, 22), "200.00": day(2026, 11, 22),
                           "63.20": day(2026, 11, 21)])
        assertRow(named(items, "Disney+"), "13.99", day(2026, 11, 22), currency: "AUD", items)
        let binge = items.first { $0.name.lowercased().hasPrefix("binge") }
        XCTAssertEqual(binge?.amount, Decimal(string: "10.00"), "Binge must be shown: \(describe(items))")
        XCTAssertNil(binge?.renewalDate, describe(items))
        XCTAssertFalse(holds(binge, "sydney"), describe(items))
        let kayo = items.first { $0.name.lowercased().hasPrefix("kayo") }
        assertRow(kayo, "25.00", day(2026, 11, 22), noDoubt: false, items)
        XCTAssertFalse(holds(kayo, "sydney"), describe(items))
        assertIfShown(items, ["uber"], at: "24.99", orBill: true)
        XCTAssertNil(named(items, "Uber One"), describe(items))
        assertIfShown(items, ["transfer", "netbank", "saver"], at: "200.00", orBill: true)
        assertIfShown(items, ["coles"], at: "63.20", orBill: true)
        XCTAssertFalse(holds(containing(items, "coles"), "0847"), describe(items))
        XCTAssertNil(containing(items, "salary", "acme"), describe(items))
    }

    func testV3AustralianSmartAccess() { checkV3(parse(StatementHoldout.australianSmartAccess, "AUD", label: "V3")) }
    func testLiveV3AustralianSmartAccess() async throws {
        checkV3(try await scan(StatementHoldout.australianSmartAccess, "AUD", label: "V3"))
    }

    // MARK: V4 A Canadian card

    func checkV4(_ items: [Item]) {
        assertCharges(items, [("22.00", "CAD"), ("3.89", "CAD"), ("41.13", "CAD"), ("11.99", "CAD")], notNames: [
            "9:41", "Cash Back Card", "Current balance", "Available credit", "Minimum payment", "Due date", "Dec 12", "Transactions",
            "Filter", "Nov 22", "Nov 20", "Nov 17"],
            rowNames: ["CRAVE", "TIM HORTONS #4417", "AMZN Mktp CA*RT4X81AB2", "SPOTIFY P2D4F6A8B0"])
        assertDays(items, ["22.00": day(2026, 11, 22), "3.89": day(2026, 11, 22), "41.13": day(2026, 11, 20), "11.99": day(2026, 11, 17)])
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 17), currency: "CAD", items)
        assertRow(named(items, "Crave"), "22.00", day(2026, 11, 22), noDoubt: false, items)
        assertIfShown(items, ["tim hortons"], at: "3.89", orBill: true)
        XCTAssertFalse(holds(containing(items, "tim hortons"), "4417"), describe(items))
        assertIfShown(items, ["amazon", "amzn"], at: "41.13", orBill: true)
        if let amazon = at(items, "41.13") { XCTAssertEqual(amazon.name, "Amazon", describe(items)) }
        XCTAssertNil(containing(items, "payment", "thank"), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 12) }, "no row dated 12 Dec: \(describe(items))")
    }

    func testV4CanadianCashBackCard() { checkV4(parse(StatementHoldout.canadianCashBackCard, "CAD", label: "V4")) }
    func testLiveV4CanadianCashBackCard() async throws {
        checkV4(try await scan(StatementHoldout.canadianCashBackCard, "CAD", label: "V4"))
    }

    // MARK: V5 A French app bank

    func checkV5(_ items: [Item]) {
        assertCharges(items, [("11.99", "EUR"), ("23.80", "EUR"), ("45.00", "EUR"), ("29.99", "EUR")], notNames: [
            "9:41", "Compte courant", "Solde au 23 novembre", "Opérations", "Aujourd'hui", "Hier", "vendredi 20 novembre",
            "Prélèvement", "Paiement par carte", "Virement reçu"],
            rowNames: ["DEEZER", "MONOPRIX PARIS 15", "SNCF CONNECT", "SALAIRE ACME SAS", "ORANGE SA"])
        assertDays(items, ["11.99": day(2026, 11, 23), "23.80": day(2026, 11, 23), "45.00": day(2026, 11, 22), "29.99": day(2026, 11, 20)])
        assertRow(named(items, "Deezer"), "11.99", day(2026, 11, 23), currency: "EUR", items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("orange") }, "29.99", day(2026, 11, 20), items)
        assertIfShown(items, ["monoprix"], at: "23.80", orBill: true)
        assertIfShown(items, ["sncf"], at: "45.00", orBill: true)
        XCTAssertNil(containing(items, "salaire", "acme"), describe(items))
    }

    func testV5FrenchCompteCourant() { checkV5(parse(StatementHoldout.frenchCompteCourant, "EUR", label: "V5")) }
    func testLiveV5FrenchCompteCourant() async throws { checkV5(try await scan(StatementHoldout.frenchCompteCourant, "EUR", label: "V5")) }

    // MARK: V6 A German app bank

    func checkV6(_ items: [Item]) {
        assertCharges(items, [("10.99", "EUR"), ("18.45", "EUR"), ("59.00", "EUR"), ("13.99", "EUR")], notNames: [
            "9:41", "Hauptkonto", "Heute", "Gestern", "Freitag, 20. November", "Lastschrift", "Kartenzahlung", "Überweisung", "Gehalt"],
            rowNames: ["Spotify", "dm-drogerie markt", "Urban Sports Club", "Max Mustermann", "Netflix", "ACME GmbH"])
        assertDays(items, ["10.99": day(2026, 11, 23), "18.45": day(2026, 11, 23), "59.00": day(2026, 11, 22), "13.99": day(2026, 11, 20)])
        assertRow(named(items, "Spotify"), "10.99", day(2026, 11, 23), currency: "EUR", items)
        assertRow(named(items, "Netflix"), "13.99", day(2026, 11, 20), items)
        assertRow(named(items, "Urban Sports Club"), "59.00", day(2026, 11, 22), items)
        assertIfShown(items, ["drogerie", "dm-"], at: "18.45", orBill: true)
        XCTAssertNil(containing(items, "mustermann", "acme"), describe(items))
        XCTAssertFalse(items.contains { hasWord($0, "max") }, "nothing named Max: \(describe(items))")
    }

    func testV6GermanHauptkonto() { checkV6(parse(StatementHoldout.germanHauptkonto, "EUR", label: "V6")) }
    func testLiveV6GermanHauptkonto() async throws { checkV6(try await scan(StatementHoldout.germanHauptkonto, "EUR", label: "V6")) }
}
