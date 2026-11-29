import XCTest
@testable import Pausely

/// The graphical batch (`WebScreens`, W1 to W6): whole phone screens drawn by WebKit with their logos, glyphs, pills,
/// chevrons, buttons and tab bars, read only as Vision reads the picture. Every shown row's date is checked.
extension ScreenshotHoldoutTests {

    /// The page drawn by WebKit, saved as `<label>.png` when the run names a folder, read by Vision, then parsed.
    @MainActor
    func webScan(_ html: String, _ currency: String, label: String) async throws -> [Item] {
        let png = try await WebShot.png(of: html, saveAs: label.lowercased())
        let observations = try await ScreenshotOCR.recognizeText(in: png)
        let items = ScreenshotParser.parse(pages: [observations], defaultCurrency: currency, now: now, calendar: calendar)
        print("HOLDOUT \(label) live vision: \(observations.map(\.text))")
        print("HOLDOUT \(label) live: \(describe(items))")
        return items
    }

    // MARK: W1 A US bank app, dark

    func checkW1(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("6.45", "USD"), ("11.99", "USD"), ("24.99", "USD")], notNames: [
            "9:41", "Everyday Checking ••4821", "Available balance", "Transfer", "Pay bills", "Deposit", "Recent transactions", "See all",
            "Nov 22", "Pending", "Nov 21", "Nov 20", "Nov 18", "Accounts", "Cards", "More", "N", "S", "PF"],
            rowNames: ["Netflix", "Starbucks", "Spotify", "Direct Deposit ACME INC", "Planet Fitness"])
        assertDays(items, ["15.49": day(2026, 11, 22), "6.45": day(2026, 11, 21), "11.99": day(2026, 11, 20), "24.99": day(2026, 11, 18)])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 22), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), items)
        XCTAssertEqual(items.first { holds($0, "Planet Fitness") }?.name, "Planet Fitness", describe(items))
        assertRow(named(items, "Planet Fitness"), "24.99", day(2026, 11, 18), items)
        assertIfShown(items, ["starbucks"], at: "6.45", orBill: true)
        XCTAssertNil(containing(items, "deposit", "acme"), describe(items))
    }

    func testLiveW1USBankDark() async throws { checkW1(try await webScan(WebScreens.w1, "USD", label: "W1")) }

    // MARK: W2 A UK app bank, light with a coral accent

    func checkW2(_ items: [Item]) {
        assertCharges(items, [("10.99", "GBP"), ("5.99", "GBP"), ("24.99", "GBP"), ("7.99", "GBP")], notNames: [
            "9:41", "Personal Account", "Spent this month", "Today", "Yesterday", "Friday 20 November", "Direct Debit", "Salary",
            "Home", "Trends", "Payments", "Help", "N", "T", "PG", "A", "›"],
            rowNames: ["Netflix", "Tesco", "PureGym", "ACME LTD", "Audible"])
        assertDays(items, ["10.99": day(2026, 11, 23), "5.99": day(2026, 11, 23), "24.99": day(2026, 11, 22), "7.99": day(2026, 11, 20)])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "10.99", day(2026, 11, 23), currency: "GBP", items)
        assertRow(named(items, "PureGym"), "24.99", day(2026, 11, 22), items)
        XCTAssertEqual(items.filter { $0.amount == Decimal(string: "24.99") }.count, 1, "PureGym shown once: \(describe(items))")
        assertRow(named(items, "Audible"), "7.99", day(2026, 11, 20), items)
        assertIfShown(items, ["tesco"], at: "5.99", orBill: true)
        XCTAssertNil(containing(items, "salary", "acme"), describe(items))
    }

    func testLiveW2UKAppLight() async throws { checkW2(try await webScan(WebScreens.w2, "GBP", label: "W2")) }

    // MARK: W3 A credit card's home, dark blue

    func checkW3(_ items: [Item]) {
        assertCharges(items, [("17.99", "USD"), ("64.12", "USD"), ("41.20", "USD"), ("2.99", "USD")], notNames: [
            "9:41", "•••• 4821", "ALEX MORGAN", "Current balance", "Available credit", "Minimum payment due", "Payment due date",
            "Dec 15", "Make a payment", "Recent activity", "Nov 22", "Nov 21", "Nov 20", "Nov 19", "Nov 15", "Home", "Activity",
            "Rewards", "Account"],
            rowNames: ["HULU", "WHOLEFDS MKT 10234", "SHELL OIL 57444", "APPLE.COM/BILL", "PAYMENT RECEIVED - THANK YOU"])
        assertDays(items, ["17.99": day(2026, 11, 22), "64.12": day(2026, 11, 21), "41.20": day(2026, 11, 20), "2.99": day(2026, 11, 19)])
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 22), items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("apple") }, "2.99", day(2026, 11, 19), noDoubt: false, items)
        assertIfShown(items, ["whole", "wholefds"], at: "64.12", orBill: true)
        XCTAssertFalse(holds(containing(items, "wholefds", "whole"), "10234"), describe(items))
        assertIfShown(items, ["shell"], at: "41.20", orBill: true)
        XCTAssertFalse(holds(containing(items, "shell"), "57444"), describe(items))
        XCTAssertNil(containing(items, "payment", "thank", "alex", "morgan"), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 15) }, "no row dated 15 Dec: \(describe(items))")
    }

    func testLiveW3CardHomeDarkBlue() async throws { checkW3(try await webScan(WebScreens.w3, "USD", label: "W3")) }

    // MARK: W4 A German app bank, light with a red accent

    func checkW4(_ items: [Item]) {
        assertCharges(items, [("10.99", "EUR"), ("34.20", "EUR"), ("39.99", "EUR"), ("13.99", "EUR")], notNames: [
            "9:41", "Girokonto", "DE12 3456 7890 1234 5678 90", "Umsätze", "Details", "Suchen", "Lastschrift · 22.11.",
            "Kartenzahlung · 21.11.", "Lastschrift · 20.11.", "Gehalt · 15.11.", "Lastschrift · 12.11.", "Lastschrift", "Kartenzahlung",
            "Finanzen", "Überweisung", "Postfach", "Mehr"],
            rowNames: ["Spotify AB", "EDEKA Markt", "Vodafone GmbH", "ACME GmbH", "Netflix International B.V."])
        assertDays(items, ["10.99": day(2026, 11, 22), "34.20": day(2026, 11, 21), "39.99": day(2026, 11, 20), "13.99": day(2026, 11, 12)])
        assertRow(named(items, "Spotify"), "10.99", day(2026, 11, 22), currency: "EUR", items)
        assertRow(named(items, "Netflix"), "13.99", day(2026, 11, 12), items)
        assertRow(named(items, "Vodafone"), "39.99", day(2026, 11, 20), items)
        assertIfShown(items, ["edeka"], at: "34.20", orBill: true)
        XCTAssertNil(containing(items, "gehalt", "acme"), describe(items))
    }

    func testLiveW4GermanAppLight() async throws { checkW4(try await webScan(WebScreens.w4, "EUR", label: "W4")) }

    // MARK: W5 A bank's website on a phone, light

    func checkW5(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("48.17", "USD"), ("11.99", "USD"), ("60.00", "USD")], notNames: [
            "9:41", "onlinebanking.example", "Account activity", "Last 30 days ▾", "All transactions ▾", "Download", "Date",
            "Description", "Amount", "Balance", "Page 1 of 4"],
            rowNames: ["NETFLIX.COM", "CHECKCARD 1120 TRADER JOE S #552", "ACME INC DES:PAYROLL", "SPOTIFY USA", "ATM WITHDRAWAL 0042 MAIN ST"])
        assertDays(items, ["15.49": day(2026, 11, 22), "11.99": day(2026, 11, 19), "60.00": day(2026, 11, 17)])
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 22), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 19), items)
        // Round 11 (T1): the wrapped description is one, so Trader Joe's must be shown.
        let trader = at(items, "48.17")
        XCTAssertEqual(trader?.name, "Trader Joe's", describe(items))
        XCTAssertTrue([day(2026, 11, 21), day(2026, 11, 20)].contains(trader?.renewalDate), "Trader Joe's day: \(describe(items))")
        assertIfShown(items, ["trader"], at: "48.17", orBill: true)
        if let atm = at(items, "60.00") { XCTAssertEqual(atm.renewalDate, day(2026, 11, 17), describe(items)) }
        assertIfShown(items, ["atm", "withdrawal"], at: "60.00", orBill: true)
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testLiveW5BankWebsite() async throws { checkW5(try await webScan(WebScreens.w5, "USD", label: "W5")) }

    // MARK: W6 A French app bank, dark

    func checkW6(_ items: [Item]) {
        assertCharges(items, [("13.49", "EUR"), ("27.80", "EUR"), ("27.99", "EUR"), ("19.99", "EUR")], notNames: [
            "9:41", "Compte courant", "Solde disponible", "Dernières opérations", "Tout voir", "Aujourd'hui", "Hier",
            "vendredi 20 novembre", "Paiement par carte", "Prélèvement", "Virement reçu", "Comptes", "Virements", "Cartes",
            "N", "C", "C+", "D", "F"],
            rowNames: ["Netflix", "Carrefour Market", "Canal+", "Virement de M. Dupont", "Free Mobile"])
        assertDays(items, ["13.49": day(2026, 11, 23), "27.80": day(2026, 11, 23), "27.99": day(2026, 11, 22), "19.99": day(2026, 11, 20)])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "13.49", day(2026, 11, 23), currency: "EUR", items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("canal") }, "27.99", day(2026, 11, 22), items)
        assertRow(named(items, "Free Mobile"), "19.99", day(2026, 11, 20), items)
        assertIfShown(items, ["carrefour"], at: "27.80", orBill: true)
        XCTAssertNil(containing(items, "virement", "dupont"), describe(items))
        XCTAssertNil(named(items, "Plus"), "nothing named after the tab: \(describe(items))")
    }

    func testLiveW6FrenchAppDark() async throws { checkW6(try await webScan(WebScreens.w6, "EUR", label: "W6")) }
}
