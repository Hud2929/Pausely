import XCTest
@testable import Pausely

/// The third graphical batch (`WebScreens`, Y1 to Y6), read only as Vision reads WebKit's picture, as batches W and X are.
/// Every shown row's date is checked.
extension ScreenshotHoldoutTests {

    // MARK: Y1 A US bank's app: the day under the amount

    func checkY1(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("6.25", "USD"), ("11.99", "USD"), ("17.99", "USD")], notNames: [
            "9:41", "Checking ••4821", "Available balance", "Activity", "Subscription", "Debit card purchase", "Direct deposit",
            "Nov 22", "Nov 21", "Nov 20", "Nov 14", "Accounts", "Pay & transfer", "Deposit", "More"],
            rowNames: ["Netflix", "Blue Bottle Coffee", "Spotify USA", "ACME Inc Payroll", "Hulu"])
        assertDays(items, ["15.49": day(2026, 11, 22), "6.25": day(2026, 11, 21), "11.99": day(2026, 11, 20), "17.99": day(2026, 11, 14)])
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 22), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), items)
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 14), items)
        assertIfShown(items, ["blue bottle"], at: "6.25", orBill: true)
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testLiveY1DayUnderTheAmount() async throws { checkY1(try await webScan(WebScreens.y1, "USD", label: "Y1")) }

    // MARK: Y2 A UK app bank, dark, day headers in shaded bands

    func checkY2(_ items: [Item]) {
        assertCharges(items, [("4.99", "GBP"), ("23.49", "GBP"), ("15.99", "GBP"), ("11.99", "GBP"), ("4.00", "GBP")], notNames: [
            "9:41", "Main account", "Today", "Yesterday", "Friday 20 November", "Pending", "Apple Music", "Salary", "Home", "Trends",
            "Payments", "Help", "D+", "S", "A", "G"],
            rowNames: ["Disney Plus", "Sainsbury's", "Apple", "ACME LTD", "Spotify", "Greggs"])
        assertDays(items, ["4.99": day(2026, 11, 23), "23.49": day(2026, 11, 23), "15.99": day(2026, 11, 22), "11.99": day(2026, 11, 20),
                           "4.00": day(2026, 11, 20)])
        assertRow(named(items, "Disney+"), "4.99", day(2026, 11, 23), currency: "GBP", items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 20), items)
        assertRow(containing(items, "Apple"), "15.99", day(2026, 11, 22), noDoubt: false, items)
        XCTAssertEqual(items.filter { $0.amount == Decimal(string: "15.99") }.count, 1, "shown once: \(describe(items))")
        assertIfShown(items, ["sainsbury"], at: "23.49", orBill: true)
        assertIfShown(items, ["greggs"], at: "4.00", orBill: true)
        XCTAssertNil(containing(items, "acme"), describe(items))
        XCTAssertFalse(items.contains { ["today", "yesterday", "friday", "november"].contains(where: $0.name.lowercased().contains) },
                       "nothing named after a day: \(describe(items))")
    }

    func testLiveY2BandedDays() async throws { checkY2(try await webScan(WebScreens.y2, "GBP", label: "Y2")) }

    // MARK: Y3 A card's app, dark: a category pill and points

    func checkY3(_ items: [Item]) {
        assertCharges(items, [("17.99", "USD"), ("64.12", "USD"), ("44.00", "USD"), ("23.45", "USD")], notNames: [
            "9:41", "Rewards Card ••1234", "Balance", "Points", "Latest transactions", "Entertainment", "Groceries", "Health",
            "Shopping", "Payment", "Nov 22", "Nov 21", "Nov 20", "Nov 19", "Nov 15", "Home", "Rewards", "Pay", "Account"],
            rowNames: ["HULU", "WHOLEFDS MKT 10234", "PELOTON MEMBERSHIP", "AMZN Mktp US*2K4LL8YH3", "PAYMENT - THANK YOU"])
        assertDays(items, ["17.99": day(2026, 11, 22), "64.12": day(2026, 11, 21), "44.00": day(2026, 11, 20), "23.45": day(2026, 11, 19)])
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 22), items)
        assertRow(named(items, "Peloton"), "44.00", day(2026, 11, 20), items)
        assertIfShown(items, ["whole", "wholefds"], at: "64.12", orBill: true)
        XCTAssertFalse(holds(containing(items, "wholefds", "whole"), "10234"), describe(items))
        assertIfShown(items, ["amazon", "amzn"], at: "23.45", orBill: true)
        if let amazon = at(items, "23.45") { XCTAssertEqual(amazon.name, "Amazon", describe(items)) }
        XCTAssertNil(containing(items, "payment", "thank"), describe(items))
    }

    func testLiveY3PillsAndPoints() async throws { checkY3(try await webScan(WebScreens.y3, "USD", label: "Y3")) }

    // MARK: Y4 A German app bank, dark: the day first in each subline

    func checkY4(_ items: [Item]) {
        assertCharges(items, [("10.99", "EUR"), ("18.45", "EUR"), ("59.00", "EUR"), ("13.99", "EUR")], notNames: [
            "9:41", "Hauptkonto", "Umsätze", "Alle anzeigen", "22.11.2026 · Lastschrift", "21.11.2026 · Kartenzahlung",
            "20.11.2026 · Lastschrift", "19.11.2026 · Überweisung", "12.11.2026 · Lastschrift", "Lastschrift", "Kartenzahlung",
            "Start", "Karten", "Sparen", "Profil"],
            rowNames: ["Spotify", "dm-drogerie markt", "Urban Sports Club", "Max Mustermann", "Netflix"])
        assertDays(items, ["10.99": day(2026, 11, 22), "18.45": day(2026, 11, 21), "59.00": day(2026, 11, 20), "13.99": day(2026, 11, 12)])
        assertRow(named(items, "Spotify"), "10.99", day(2026, 11, 22), currency: "EUR", items)
        assertRow(named(items, "Netflix"), "13.99", day(2026, 11, 12), items)
        assertRow(named(items, "Urban Sports Club"), "59.00", day(2026, 11, 20), items)
        assertIfShown(items, ["drogerie", "dm-"], at: "18.45", orBill: true)
        XCTAssertNil(containing(items, "mustermann"), describe(items))
        XCTAssertFalse(items.contains { hasWord($0, "max") }, "nothing named Max: \(describe(items))")
    }

    func testLiveY4GermanDayFirst() async throws { checkY4(try await webScan(WebScreens.y4, "EUR", label: "Y4")) }

    // MARK: Y5 A French bank's website: a narrow table whose descriptions wrap

    func checkY5(_ items: [Item]) {
        assertCharges(items, [("13.49", "EUR"), ("23.80", "EUR"), ("11.99", "EUR"), ("29.99", "EUR")], notNames: [
            "9:41", "banque.example", "Mes opérations", "30 derniers jours ▾", "Date", "Libellé", "Débit", "Crédit",
            "Solde au 22/11 : 1 204,33 €", "Solde"],
            rowNames: ["PRLV SEPA NETFLIX INTERNATIONAL B.V.", "CARTE 20/11 MONOPRIX PARIS 15", "VIR SEPA ACME SAS SALAIRE NOVEMBRE",
                       "PRLV SEPA DEEZER PREMIUM", "PRLV SEPA ORANGE SA"])
        assertDays(items, ["13.49": day(2026, 11, 22), "11.99": day(2026, 11, 18), "29.99": day(2026, 11, 14)])
        assertRow(named(items, "Netflix"), "13.49", day(2026, 11, 22), currency: "EUR", items)
        assertRow(containing(items, "Deezer"), "11.99", day(2026, 11, 18), items)
        assertRow(named(items, "Orange"), "29.99", day(2026, 11, 14), items)
        assertIfShown(items, ["monoprix"], at: "23.80", orBill: true)
        if let monoprix = at(items, "23.80") {
            XCTAssertTrue([day(2026, 11, 21), day(2026, 11, 20)].contains(monoprix.renewalDate), "Monoprix's day: \(describe(items))")
            XCTAssertFalse(holds(monoprix, "carte", "20/11"), describe(items))
        }
        XCTAssertNil(containing(items, "salaire", "acme"), describe(items))
    }

    func testLiveY5FrenchWebsiteTable() async throws { checkY5(try await webScan(WebScreens.y5, "EUR", label: "Y5")) }

    // MARK: Y6 An Australian bank's app: a balance under each settled amount

    func checkY6(_ items: [Item]) {
        assertCharges(items, [("10.00", "AUD"), ("13.99", "AUD"), ("200.00", "AUD"), ("63.20", "AUD")], notNames: [
            "9:41", "Smart Access", "Available", "Balance", "Pending", "Sun 22 Nov", "Sat 21 Nov", "Home", "Accounts", "Pay", "Cards"],
            rowNames: ["BINGE SYDNEY AU", "DISNEY PLUS Sydney AU", "Transfer to NetBank Saver", "Coles 0847 Marrickville NS", "Salary ACME PTY LTD"])
        assertDays(items, ["10.00": nil, "13.99": day(2026, 11, 22), "200.00": day(2026, 11, 22), "63.20": day(2026, 11, 21)])
        assertRow(named(items, "Disney+"), "13.99", day(2026, 11, 22), currency: "AUD", items)
        let binge = named(items, "Binge")
        XCTAssertEqual(binge?.amount, Decimal(string: "10.00"), "Binge must be shown: \(describe(items))")
        XCTAssertNil(binge?.renewalDate, describe(items))
        assertIfShown(items, ["transfer", "netbank", "saver"], at: "200.00", orBill: true)
        assertIfShown(items, ["coles"], at: "63.20", orBill: true)
        XCTAssertFalse(holds(containing(items, "coles"), "0847"), describe(items))
        XCTAssertNil(containing(items, "salary", "acme"), describe(items))
    }

    func testLiveY6BalanceUnderEachAmount() async throws { checkY6(try await webScan(WebScreens.y6, "AUD", label: "Y6")) }
}
