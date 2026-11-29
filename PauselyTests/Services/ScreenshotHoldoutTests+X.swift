import XCTest
@testable import Pausely

/// The second graphical batch (`WebScreens`, X1 to X6), read only as Vision reads WebKit's picture, as batch W is.
/// Every shown row's date is checked.
extension ScreenshotHoldoutTests {

    // MARK: X1 A US credit union's app, light with a green accent

    func checkX1(_ items: [Item]) {
        assertCharges(items, [("13.99", "USD"), ("12.85", "USD"), ("44.00", "USD"), ("60.00", "USD")], notNames: [
            "9:41", "Good morning, Alex", "Checking ••1203", "Available", "Savings ••8890", "Transactions", "Nov 22 · Recurring",
            "Nov 21 · Debit card", "Nov 20 · Direct deposit", "Nov 18 · Recurring", "Nov 17 · Transfer", "Recurring", "Debit card",
            "Direct deposit", "Home", "Move money", "Cards", "Menu"],
            rowNames: ["YouTube Premium", "Chipotle 1422", "Payroll ACME CORP", "Peloton", "Zelle to Sam Lee"])
        assertDays(items, ["13.99": day(2026, 11, 22), "12.85": day(2026, 11, 21), "44.00": day(2026, 11, 18), "60.00": day(2026, 11, 17)])
        assertRow(named(items, "YouTube Premium"), "13.99", day(2026, 11, 22), items)
        assertRow(named(items, "Peloton"), "44.00", day(2026, 11, 18), items)
        assertIfShown(items, ["chipotle"], at: "12.85", orBill: true)
        XCTAssertFalse(holds(containing(items, "chipotle"), "1422"), describe(items))
        assertIfShown(items, ["zelle", "sam lee"], at: "60.00", orBill: true)
        XCTAssertNil(containing(items, "payroll", "acme"), describe(items))
    }

    func testLiveX1CreditUnionGreen() async throws { checkX1(try await webScan(WebScreens.x1, "USD", label: "X1")) }

    // MARK: X2 A UK high-street bank's app, dark navy

    func checkX2(_ items: [Item]) {
        assertCharges(items, [("10.99", "GBP"), ("23.40", "GBP"), ("46.00", "GBP"), ("7.99", "GBP")], notNames: [
            "9:41", "Current Account", "20-00-00 · 12345678", "Available £1,982.16", "Statements", "Details", "Monday 23 November",
            "Friday 20 November", "Wednesday 18 November", "Card payment", "Contactless", "Direct Debit", "Bank credit", "Home",
            "Payments", "Cards", "Help", "D+"],
            rowNames: ["Netflix.com", "Tesco Stores 2041", "Sky Digital", "ACME Ltd", "Disney Plus"])
        assertDays(items, ["10.99": day(2026, 11, 23), "23.40": day(2026, 11, 23), "46.00": day(2026, 11, 20), "7.99": day(2026, 11, 18)])
        XCTAssertEqual(items.first { holds($0, "Netflix") }?.name, "Netflix", describe(items))
        assertRow(named(items, "Netflix"), "10.99", day(2026, 11, 23), currency: "GBP", items)
        assertRow(named(items, "Sky Digital"), "46.00", day(2026, 11, 20), items)
        assertRow(named(items, "Disney+"), "7.99", day(2026, 11, 18), items)
        assertIfShown(items, ["tesco"], at: "23.40", orBill: true)
        XCTAssertFalse(holds(containing(items, "tesco"), "2041"), describe(items))
        XCTAssertNil(containing(items, "acme"), describe(items))
        // Nothing made from the sort code and the account number: every row's day is its own.
        for item in items {
            XCTAssertTrue([day(2026, 11, 23), day(2026, 11, 20), day(2026, 11, 18)].contains(item.renewalDate), "\(item.name)'s day: \(describe(items))")
        }
    }

    func testLiveX2HighStreetNavy() async throws { checkX2(try await webScan(WebScreens.x2, "GBP", label: "X2")) }

    // MARK: X3 A credit card's home with its figures in tiles, light

    func checkX3(_ items: [Item]) {
        assertCharges(items, [("17.99", "USD"), ("48.17", "USD"), ("17.00", "USD"), ("18.32", "USD")], notNames: [
            "9:41", "Platinum Card ••1234", "Current balance", "Available credit", "Minimum due", "Due date", "Dec 15", "Pay card",
            "Recent activity", "View all", "Nov 22", "Nov 21", "Nov 20", "Nov 19", "Nov 15", "Home", "Activity", "Offers", "Account"],
            rowNames: ["HULU", "TRADER JOE S #552", "NYTIMES*NYTIMES DISC", "UBER *TRIP HELP.UBER.COM", "AUTOPAY PAYMENT - THANK YOU"])
        assertDays(items, ["17.99": day(2026, 11, 22), "48.17": day(2026, 11, 21), "17.00": day(2026, 11, 20), "18.32": day(2026, 11, 19)])
        assertRow(named(items, "Hulu"), "17.99", day(2026, 11, 22), items)
        assertRow(containing(items, "Times", "NYT"), "17.00", day(2026, 11, 20), noDoubt: false, items)
        assertIfShown(items, ["trader"], at: "48.17", orBill: true)
        if let trader = at(items, "48.17") { XCTAssertEqual(trader.name, "Trader Joe's", describe(items)) }
        assertIfShown(items, ["uber"], at: "18.32", orBill: true)
        XCTAssertNil(containing(items, "payment", "thank", "autopay"), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 15) }, "no row dated 15 Dec: \(describe(items))")
    }

    func testLiveX3CardTiles() async throws { checkX3(try await webScan(WebScreens.x3, "USD", label: "X3")) }

    // MARK: X4 A Spanish bank's app, light with a blue accent

    func checkX4(_ items: [Item]) {
        assertCharges(items, [("12.99", "EUR"), ("54.30", "EUR"), ("10.99", "EUR"), ("20.00", "EUR"), ("39.90", "EUR")], notNames: [
            "9:41", "Cuenta Nómina", "Saldo disponible", "Últimos movimientos", "Ver todos", "Hoy", "Ayer", "viernes, 20 de noviembre",
            "Recibo domiciliado", "Compra con tarjeta", "Bizum enviado", "Inicio", "Cuentas", "Tarjetas", "Más"],
            rowNames: ["Netflix", "Mercadona", "Spotify", "María López", "ACME SL", "Movistar"])
        assertDays(items, ["12.99": day(2026, 11, 23), "54.30": day(2026, 11, 23), "10.99": day(2026, 11, 22), "20.00": day(2026, 11, 22),
                           "39.90": day(2026, 11, 20)])
        assertRow(named(items, "Netflix"), "12.99", day(2026, 11, 23), currency: "EUR", items)
        assertRow(named(items, "Spotify"), "10.99", day(2026, 11, 22), items)
        assertRow(named(items, "Movistar"), "39.90", day(2026, 11, 20), items)
        assertIfShown(items, ["mercadona"], at: "54.30", orBill: true)
        assertIfShown(items, ["maría", "maria", "bizum"], at: "20.00", orBill: true)
        XCTAssertNil(containing(items, "nómina", "nomina", "acme"), describe(items))
    }

    func testLiveX4SpanishBlue() async throws { checkX4(try await webScan(WebScreens.x4, "EUR", label: "X4")) }

    // MARK: X5 A Japanese card's app, light

    func checkX5(_ items: [Item]) {
        assertCharges(items, [("1490", "JPY"), ("580", "JPY"), ("980", "JPY"), ("648", "JPY"), ("600", "JPY")], notNames: [
            "9:41", "ご利用明細", "11月のご利用金額", "11月22日(日)", "11月20日(金)", "11月18日(水)", "ホーム", "明細", "ポイント", "メニュー"],
            rowNames: ["ネットフリックス", "スターバックス", "SPOTIFY", "セブン-イレブン", "アマゾンプライム"])
        assertDays(items, ["1490": day(2026, 11, 22), "580": day(2026, 11, 22), "980": day(2026, 11, 20), "648": day(2026, 11, 20),
                           "600": day(2026, 11, 18)])
        assertRow(named(items, "Netflix"), "1490", day(2026, 11, 22), currency: "JPY", items)
        assertRow(named(items, "Spotify"), "980", day(2026, 11, 20), items)
        assertRow(named(items, "Amazon Prime"), "600", day(2026, 11, 18), items)
        assertIfShown(items, ["スターバックス", "starbucks"], at: "580", orBill: true)
        assertIfShown(items, ["セブン", "7-eleven", "seven"], at: "648", orBill: true)
    }

    func testLiveX5JapaneseCard() async throws { checkX5(try await webScan(WebScreens.x5, "JPY", label: "X5")) }

    // MARK: X6 An Arabic bank's app, right to left, dark green

    func checkX6(_ items: [Item]) {
        assertCharges(items, [("49.00", "SAR"), ("230.50", "SAR"), ("21.99", "SAR"), ("26.99", "SAR")], notNames: [
            "9:41", "الحساب الجاري", "الرصيد المتاح", "آخر العمليات", "عرض الكل", "اليوم", "أمس", "20 نوفمبر 2026", "شراء عبر الإنترنت",
            "إيداع", "الرئيسية", "التحويلات", "البطاقات", "المزيد"],
            rowNames: ["Netflix", "هايبر بنده", "Spotify", "راتب شركة أكمي", "يوتيوب بريميوم"])
        assertDays(items, ["49.00": day(2026, 11, 23), "230.50": day(2026, 11, 23), "21.99": day(2026, 11, 22), "26.99": day(2026, 11, 20)])
        assertRow(named(items, "Netflix"), "49.00", day(2026, 11, 23), currency: "SAR", items)
        assertRow(named(items, "Spotify"), "21.99", day(2026, 11, 22), items)
        assertRow(named(items, "YouTube Premium"), "26.99", day(2026, 11, 20), items)
        assertIfShown(items, ["هايبر", "hyperpanda", "panda"], at: "230.50", orBill: true)
        XCTAssertNil(containing(items, "راتب", "أكمي", "acme"), describe(items))
    }

    func testLiveX6ArabicRightToLeft() async throws { checkX6(try await webScan(WebScreens.x6, "SAR", label: "X6")) }
}
