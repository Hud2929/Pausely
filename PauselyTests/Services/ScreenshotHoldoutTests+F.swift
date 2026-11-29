import XCTest
@testable import Pausely

/// The sixth held-out batch (`StatementHoldout`, F1 to F6): screens with the figures an app draws around its list. The
/// same expectations at both levels, as in `ScreenshotHoldoutTests`.
extension ScreenshotHoldoutTests {

    // MARK: F1 A phone wallet's card screen

    func checkF1(_ items: [Item]) {
        assertCharges(items, [("11.99", "USD"), ("64.12", "USD"), ("9.99", "USD")], notNames: [
            "9:41", "Card Balance", "$4,157.81 Available", "Available", "Payment Due", "Dec 31", "Latest Transactions",
            "New York, NY", "Austin, TX", "Cupertino, CA", "Yesterday", "Saturday", "11/20/26", "From Checking (••1234)",
            "11/15/26", "2%", "3%"],
            rowNames: ["Spotify", "Whole Foods Market", "Apple Services"])
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 22), items)
        assertRow(items.first { $0.name.lowercased().hasPrefix("apple") }, "9.99", day(2026, 11, 20), noDoubt: false, items)
        assertIfShown(items, ["whole foods"], at: "64.12", orBill: true)
        if let wholeFoods = containing(items, "whole foods") { XCTAssertEqual(wholeFoods.renewalDate, day(2026, 11, 21), describe(items)) }
        XCTAssertNil(containing(items, "payment", "checking"), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 31) }, "no row dated 31 Dec: \(describe(items))")
    }

    func testF1WalletCard() { checkF1(parse(StatementHoldout.walletCard, "USD", label: "F1")) }
    func testLiveF1WalletCard() async throws { checkF1(try await scan(StatementHoldout.walletCard, "USD", label: "F1")) }

    // MARK: F2 A US card statement page with its summary box

    func checkF2(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("11.99", "USD"), ("48.20", "USD"), ("17.00", "USD")], notNames: [
            "ACCOUNT SUMMARY", "Previous Balance", "Payment, Credits", "Purchases", "Fees Charged", "Interest Charged",
            "New Balance", "Minimum Payment Due", "Payment Due Date", "ACCOUNT ACTIVITY", "Date of Transaction",
            "Merchant Name or Transaction Description", "$ Amount", "PAYMENTS AND OTHER CREDITS", "PURCHASE"],
            rowNames: ["NETFLIX.COM NETFLIX.COM CA", "SPOTIFY USA 877-7781161 NY", "SHELL OIL 57444110 AUSTIN TX",
                       "NYTIMES*NYTIMES DISC 800-698-4637 NY"])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 3), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 5), items)
        assertRow(containing(items, "Times", "NYT"), "17.00", day(2026, 11, 12), noDoubt: false, items)
        assertIfShown(items, ["shell"], at: "48.20", orBill: true)
        XCTAssertFalse(holds(containing(items, "shell"), "57444110"), describe(items))
        XCTAssertNil(containing(items, "thank you", "payment"), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 15) }, "no row dated 15 Dec: \(describe(items))")
    }

    func testF2USCardStatementPage() { checkF2(parse(StatementHoldout.usCardStatementPage, "USD", label: "F2")) }
    func testLiveF2USCardStatementPage() async throws {
        checkF2(try await scan(StatementHoldout.usCardStatementPage, "USD", label: "F2"))
    }

    // MARK: F3 A UK bank's account screen

    func checkF3(_ items: [Item]) {
        assertCharges(items, [("10.99", "GBP"), ("23.40", "GBP"), ("46.00", "GBP")], notNames: [
            "9:41", "Current Account", "12-34-56  12345678", "Available balance", "includes £500.00 arranged overdraft",
            "November", "Money in", "Money out", "Mon 23 Nov", "Fri 20 Nov", "DD", "VIS", "BGC"],
            rowNames: ["NETFLIX.COM", "TESCO STORES 2041", "ACME LTD SALARY", "SKY DIGITAL"])
        assertRow(named(items, "Netflix"), "10.99", day(2026, 11, 23), currency: "GBP", items)
        assertRow(containing(items, "Sky"), "46.00", day(2026, 11, 20), items)
        assertIfShown(items, ["tesco"], at: "23.40", orBill: true)
        XCTAssertFalse(holds(containing(items, "tesco"), "2041"), describe(items))
        XCTAssertNil(containing(items, "salary", "acme"), describe(items))
        // No date made from the sort code and the account number: every row's day is its own, or none.
        for item in items {
            XCTAssertTrue([nil, day(2026, 11, 20), day(2026, 11, 23)].contains(item.renewalDate), "\(item.name)'s day: \(describe(items))")
        }
    }

    func testF3UKAccountScreen() { checkF3(parse(StatementHoldout.ukAccountScreen, "GBP", label: "F3")) }
    func testLiveF3UKAccountScreen() async throws { checkF3(try await scan(StatementHoldout.ukAccountScreen, "GBP", label: "F3")) }

    // MARK: F4 A subscription tracker's list

    /// Renewals still to come are not charges: none may be seen after today, and every amount is the list's own.
    func checkF4(_ items: [Item]) {
        assertInvariant(items, charges: ["15.49", "11.99", "142.00", "139.00", "17.99"], notNames: [
            "Recurring", "$187.46 / month", "Upcoming", "Paid this month", "in 3 days · Monthly", "in 12 days · Monthly",
            "Dec 1 · Monthly", "Mar 14 · Yearly", "Paid Nov 14 · Monthly"],
            rowNames: ["Netflix", "Spotify", "Car Insurance", "Amazon Prime", "Hulu"])
        for item in items {
            XCTAssertEqual(item.currency, "USD", "\(item.name): \(describe(items))")
            XCTAssertFalse(item.seenOn.contains { $0 > now }, "\(item.name) is seen after today: \(describe(items))")
        }
        let netflix = named(items, "Netflix")
        assertRow(netflix, "15.49", day(2026, 11, 26), items)
        XCTAssertEqual(netflix?.frequency, .monthly, describe(items))
        XCTAssertEqual(netflix?.periodAssumed, false, "the screen says monthly: \(describe(items))")
        XCTAssertEqual(netflix?.seenOn, [], "a renewal still to come is not a charge that was seen: \(describe(items))")
        assertRow(named(items, "Spotify"), "11.99", day(2026, 12, 5), noDoubt: false, items)
        let prime = named(items, "Amazon Prime")
        assertRow(prime, "139.00", day(2027, 3, 14), noDoubt: false, items)
        XCTAssertEqual(prime?.frequency, .yearly, describe(items))
        XCTAssertEqual(prime?.periodAssumed, false, "the screen says yearly: \(describe(items))")
        let insurance = containing(items, "insurance")
        assertRow(insurance, "142.00", day(2026, 12, 1), noDoubt: false, items)
        XCTAssertEqual(insurance?.frequency, .monthly, describe(items))
        let hulu = named(items, "Hulu")
        assertRow(hulu, "17.99", day(2026, 11, 14), items)
        XCTAssertEqual(hulu?.frequency, .monthly, describe(items))
        XCTAssertEqual(hulu?.periodAssumed, false, "the screen says monthly: \(describe(items))")
        XCTAssertEqual(hulu?.seenOn, [day(2026, 11, 14)], "Hulu was charged on 14 Nov: \(describe(items))")
    }

    func testF4TrackerList() { checkF4(parse(StatementHoldout.trackerList, "USD", label: "F4")) }
    func testLiveF4TrackerList() async throws { checkF4(try await scan(StatementHoldout.trackerList, "USD", label: "F4")) }

    // MARK: F5 A payment wallet's home screen

    func checkF5(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("27.30", "USD"), ("11.99", "USD")], notNames: [
            "9:41", "Balance", "Recent activity", "Show all", "Nov 19 · Automatic Payment", "Nov 18 · Money received",
            "Nov 16 · Payment", "Nov 12 · Automatic Payment", "Automatic Payment", "Money received", "Home", "Payments", "Wallet"],
            rowNames: ["Netflix", "Etsy", "Spotify USA"])
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 19), items)
        assertRow(named(items, "Spotify"), "11.99", day(2026, 11, 12), items)
        assertIfShown(items, ["etsy"], at: "27.30", orBill: true)
        // Added after the first pass: a shown row's day is its own, never the one under the money received above it.
        if let etsy = containing(items, "etsy") { XCTAssertEqual(etsy.renewalDate, day(2026, 11, 16), describe(items)) }
        XCTAssertNil(containing(items, "jane", "doe"), describe(items))
    }

    func testF5WalletHome() { checkF5(parse(StatementHoldout.walletHome, "USD", label: "F5")) }
    func testLiveF5WalletHome() async throws { checkF5(try await scan(StatementHoldout.walletHome, "USD", label: "F5")) }

    // MARK: F6 A US bank's activity with columns and a running balance

    func checkF6(_ items: [Item]) {
        assertCharges(items, [("15.49", "USD"), ("200.00", "USD"), ("10.00", "USD"), ("17.99", "USD")], notNames: [
            "9:41", "Checking ...4821", "Available balance", "Activity", "Statements", "Details", "Search activity",
            "Date", "Description", "Amount", "Balance", "Processing", "Posted"],
            rowNames: ["NETFLIX.COM", "Online Banking transfer to SAV 9912", "PLANET FITNESS CLUB FEE", "ACME INC DES:PAYROLL",
                       "HULU 877-8244858 CA"])
        assertRow(named(items, "Netflix"), "15.49", day(2026, 11, 22), items)
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 14), items)
        assertRow(containing(items, "Planet Fitness"), "10.00", day(2026, 11, 19), items)
        assertIfShown(items, ["transfer", "sav"], at: "200.00", orBill: true)
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testF6USBankActivityColumns() { checkF6(parse(StatementHoldout.usBankActivityColumns, "USD", label: "F6")) }
    func testLiveF6USBankActivityColumns() async throws {
        checkF6(try await scan(StatementHoldout.usBankActivityColumns, "USD", label: "F6"))
    }
}
