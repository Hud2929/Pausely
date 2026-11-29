import XCTest
@testable import Pausely

/// The fourth graphical batch (`WebScreens`, Z1 to Z6), read only as Vision reads WebKit's picture, as batches W, X and Y
/// are. Every shown row's date is checked.
extension ScreenshotHoldoutTests {

    // MARK: Z1 A US bank's app: long descriptors that wrap in the row

    func checkZ1(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("48.17", "USD"), ("11.99", "USD"), ("10.00", "USD")], notNames: [
            "9:41", "Total Checking (...4821)", "Available balance", "Transactions", "Details", "Pending", "Posted", "Nov 22", "Nov 21",
            "Nov 20", "Nov 19", "Nov 18", "Accounts", "Pay & transfer", "Plan & track", "More"],
            rowNames: ["NETFLIX.COM 866-579-7172 LOS GATOS CA", "CHECKCARD 1120 TRADER JOE S #552 AUSTIN TX", "SPOTIFY USA 877-7781161 NY",
                       "PLANET FITNESS CLUB FEE 512-555-0142 TX"])
        assertDays(items, ["15.49": day(2026, 11, 22), "11.99": day(2026, 11, 19), "10.00": day(2026, 11, 18)])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 22), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 19), items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("planet fitness") }, "10.00", day(2026, 11, 18), items)
        assertIfShown(items, ["trader"], at: "48.17", orBill: true)
        if let trader = at(items, "48.17") {
            XCTAssertEqual(trader.name, "Trader Joe's", describe(items))
            XCTAssertTrue([day(2026, 11, 21), day(2026, 11, 20)].contains(trader.renewalDate), "Trader Joe's day: \(describe(items))")
        }
        XCTAssertNil(containing(items, "payroll", "acme", "alex", "morgan"), describe(items))
        XCTAssertFalse(items.contains { $0.name.range(of: #"\d{3}-\d{3,4}"#, options: .regularExpression) != nil },
                       "no phone number in a name: \(describe(items))")
    }

    func testLiveZ1WrappedDescriptors() async throws { checkZ1(try await webScan(WebScreens.z1, "USD", label: "Z1")) }

    // MARK: Z2 A UK money app: the card's own currency under the charge

    func checkZ2(_ items: [Item]) {
        assertCharges(items, [("11.99", "GBP"), ("15.72", "GBP"), ("32.10", "GBP"), ("6.99", "GBP")], notNames: [
            "9:41", "Transactions", "November", "20 Nov, 09:14", "19 Nov, 18:02", "18 Nov, 12:30", "17 Nov, 07:45", "15 Nov, 08:00",
            "Home", "Invest", "Payments", "Crypto", "Lifestyle", "S", "O", "A", "D"],
            rowNames: ["Spotify", "OpenAI", "Amazon", "Duolingo", "Top-up from •• 4821"])
        assertDays(items, ["11.99": day(2026, 11, 20), "15.72": day(2026, 11, 19), "32.10": day(2026, 11, 18), "6.99": day(2026, 11, 17)])
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), currency: "GBP", items)
        assertRow(named(items, "Duolingo"), "6.99", day(2026, 11, 17), currency: "GBP", items)
        assertRow(containing(items, "OpenAI", "ChatGPT"), "15.72", day(2026, 11, 19), noDoubt: false, currency: "GBP", items)
        assertIfShown(items, ["amazon"], at: "32.10", orBill: true)
        XCTAssertNil(containing(items, "top-up", "top up"), describe(items))
    }

    func testLiveZ2CardCurrencyUnder() async throws { checkZ2(try await webScan(WebScreens.z2, "GBP", label: "Z2")) }

    // MARK: Z3 A Canadian bank's app: charges unsigned

    func checkZ3(_ items: [Item]) {
        assertCharges(items, [("16.49", "CAD"), ("3.89", "CAD"), ("72.32", "CAD"), ("34.99", "CAD")], notNames: [
            "9:41", "Chequing", "Balance", "Available", "Transactions", "Filter", "Nov 22, 2026", "Nov 20, 2026", "Nov 18, 2026",
            "Visa Debit purchase", "Point of sale", "Direct deposit", "Pre-authorized debit", "Home", "Move money", "Invest", "More"],
            rowNames: ["NETFLIX.COM", "TIM HORTONS #4417", "PAYROLL DEPOSIT ACME", "BELL MOBILITY", "GOODLIFE FITNESS"])
        assertDays(items, ["16.49": day(2026, 11, 22), "3.89": day(2026, 11, 22), "72.32": day(2026, 11, 20), "34.99": day(2026, 11, 18)])
        assertRow(named(items, "Netflix"), "16.49", day(2026, 11, 22), currency: "CAD", items)
        assertRow(named(items, "Goodlife Fitness"), "34.99", day(2026, 11, 18), items)
        assertRow(named(items, "Bell Mobility"), "72.32", day(2026, 11, 20), noDoubt: false, items)
        assertIfShown(items, ["tim hortons"], at: "3.89", orBill: true)
        XCTAssertFalse(holds(containing(items, "tim hortons"), "4417"), describe(items))
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testLiveZ3UnsignedCharges() async throws { checkZ3(try await webScan(WebScreens.z3, "CAD", label: "Z3")) }

    // MARK: Z4 A bank's subscriptions tab: a link in every row

    /// Renewals still to come are not charges: none may be seen after today, and every amount is the list's own.
    func checkZ4(_ items: [Item]) {
        assertInvariant(items, charges: ["10.99", "11.99", "14.99", "7.99"], notNames: [
            "9:41", "Subscriptions", "3 active · £37.97 a month", "Next payment 26 Nov", "Next payment 5 Dec", "Next payment 12 Dec",
            "Manage", "Monthly", "Ended", "Ended 3 Nov", "Home", "Payments", "Help", "N", "S", "X", "D+"],
            rowNames: ["Netflix", "Spotify", "Xbox Game Pass", "Disney Plus"])
        for item in items {
            XCTAssertEqual(item.currency, "GBP", "\(item.name): \(describe(items))")
            XCTAssertFalse(item.seenOn.contains { $0 > now }, "\(item.name) is seen after today: \(describe(items))")
        }
        let netflix = named(items, "Netflix")
        assertRow(netflix, "10.99", day(2026, 11, 26), items)
        XCTAssertEqual(netflix?.frequency, .monthly, describe(items))
        XCTAssertEqual(netflix?.periodAssumed, false, "the screen says monthly: \(describe(items))")
        XCTAssertEqual(netflix?.seenOn, [], "a payment still to come was not seen: \(describe(items))")
        let spotify = named(items, "Spotify")
        assertRow(spotify, "11.99", day(2026, 12, 5), noDoubt: false, items)
        XCTAssertEqual(spotify?.frequency, .monthly, describe(items))
        let pass = containing(items, "Game Pass")
        assertRow(pass, "14.99", day(2026, 12, 12), items)
        XCTAssertEqual(pass?.frequency, .monthly, describe(items))
        if let disney = at(items, "7.99") { XCTAssertTrue(disney.isCancelled, "Disney+ ended: \(describe(items))") }
        XCTAssertNil(named(items, "Manage"), describe(items))
        XCTAssertNil(named(items, "Monthly"), describe(items))
    }

    func testLiveZ4SubscriptionsTab() async throws { checkZ4(try await webScan(WebScreens.z4, "GBP", label: "Z4")) }

    // MARK: Z5 A Mexican bank's app: pesos

    func checkZ5(_ items: [Item]) {
        assertCharges(items, [("219.00", "MXN"), ("600.00", "MXN"), ("129.00", "MXN"), ("1500.00", "MXN"), ("399.00", "MXN")], notNames: [
            "9:41", "Cuenta Débito ••4821", "Saldo disponible", "Movimientos", "Ver más", "Hoy", "Ayer", "20 nov", "Cargo recurrente",
            "Compra con tarjeta", "Transferencia", "Depósito", "Inicio", "Transferir", "Pagar", "Más"],
            rowNames: ["NETFLIX MEXICO", "OXXO GAS QUERETARO", "SPOTIFY MEXICO", "SPEI ENVIADO JUAN PEREZ", "NOMINA ACME SA DE CV", "TELCEL"])
        assertDays(items, ["219.00": day(2026, 11, 23), "600.00": day(2026, 11, 23), "129.00": day(2026, 11, 22), "1500.00": day(2026, 11, 22),
                           "399.00": day(2026, 11, 20)])
        assertRow(named(items, "Netflix"), "219.00", day(2026, 11, 23), currency: "MXN", items)
        assertRow(named(items, "Spotify"), "129.00", day(2026, 11, 22), items)
        assertRow(named(items, "Telcel"), "399.00", day(2026, 11, 20), items)
        assertIfShown(items, ["oxxo"], at: "600.00", orBill: true)
        assertIfShown(items, ["spei", "juan", "perez"], at: "1500.00", orBill: true)
        XCTAssertNil(containing(items, "nomina", "nómina", "acme"), describe(items))
    }

    func testLiveZ5MexicanPesos() async throws { checkZ5(try await webScan(WebScreens.z5, "MXN", label: "Z5")) }

    // MARK: Z6 A German savings bank's app: a weekday and a short date as day headers

    func checkZ6(_ items: [Item]) {
        assertCharges(items, [("13.99", "EUR"), ("42.10", "EUR"), ("39.95", "EUR"), ("10.99", "EUR")], notNames: [
            "9:41", "Girokonto", "DE12 3456 7890 1234 5678 90", "Umsätze", "Vorgemerkt", "Mo., 23.11.", "Fr., 20.11.", "Mi., 18.11.",
            "Lastschrift", "Kartenzahlung", "Lohn/Gehalt", "Finanzen", "Überweisen", "Postfach", "Mehr"],
            rowNames: ["Netflix International B.V.", "REWE Markt GmbH", "Telekom Deutschland GmbH", "ACME GmbH", "Spotify AB"])
        assertDays(items, ["13.99": nil, "42.10": day(2026, 11, 23), "39.95": day(2026, 11, 20), "10.99": day(2026, 11, 18)])
        let netflix = named(items, "Netflix")
        XCTAssertEqual(netflix?.amount, Decimal(string: "13.99"), describe(items))
        XCTAssertNil(netflix?.renewalDate, describe(items))
        XCTAssertNil(netflix?.doubt, describe(items))
        assertRow(named(items, "Spotify"), "10.99", day(2026, 11, 18), currency: "EUR", items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("telekom") }, "39.95", day(2026, 11, 20), items)
        assertIfShown(items, ["rewe"], at: "42.10", orBill: true)
        XCTAssertNil(containing(items, "gehalt", "acme"), describe(items))
    }

    func testLiveZ6GermanShortDates() async throws { checkZ6(try await webScan(WebScreens.z6, "EUR", label: "Z6")) }
}
