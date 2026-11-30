import CoreGraphics
import XCTest
@testable import Pausely

/// R15 (2026-11-29): the rules the first real bank pictures called for, each on a made-up screen with invented merchants. A row
/// is shown only where the page shows a list of charges or of subscriptions, and only when it reads as a row: a sentence, a
/// balance, a pot, money coming in, a fragment or a count of rows is never one. A tilted phone is turned upright, a mark Vision
/// confuses with the reader's own is the reader's, and a list that leaves its charges unmarked is still read.
final class ScreenshotRealPictureRuleTests: XCTestCase {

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

    private func row(_ name: String, _ amount: String, y: CGFloat, under: String? = nil) -> [StatementInk] {
        [StatementInk(name, x: 130, y: y, size: 30, bold: true), StatementInk(amount, y: y, size: 30, right: true)]
            + (under.map { [StatementInk($0, x: 130, y: y + 44, size: 24, muted: true)] } ?? [])
    }

    private func names(_ items: [Item]) -> [String] { items.map(\.name).sorted() }

    // MARK: - O1, O2 A picture of a tilted phone, cut by the picture's edge

    /// A run drawn at `(x, y, w, h)` (upright, normalized, origin at the bottom left) on a phone turned by `degrees` about the
    /// picture's middle, as Vision reports it: its corners lean, and its box is the upright box around them.
    private func tilted(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, degrees: Double,
                        size: CGSize = CGSize(width: 1000, height: 2000)) -> ReadRun {
        let radians = degrees * .pi / 180
        func turn(_ px: CGFloat, _ py: CGFloat) -> CGPoint {
            let dx = Double(px - 0.5) * Double(size.width), dy = Double(py - 0.5) * Double(size.height)
            return CGPoint(x: (dx * cos(radians) - dy * sin(radians)) / Double(size.width) + 0.5,
                           y: (dx * sin(radians) + dy * cos(radians)) / Double(size.height) + 0.5)
        }
        let corners = [turn(x, y), turn(x + w, y), turn(x + w, y + h), turn(x, y + h)]
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return ReadRun(text: text, boundingBox: CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!),
                       bottomLeft: corners[0], bottomRight: corners[1], topRight: corners[2], topLeft: corners[3])
    }

    func testATiltedPhoneIsTurnedUprightAndWhatIsNotOnItIsLeftOut() {
        let size = CGSize(width: 1000, height: 2000)
        var runs = [tilted("Transactions", 0.30, 0.66, 0.25, 0.012, degrees: -13), tilted("Today", 0.30, 0.62, 0.10, 0.010, degrees: -13)]
        for (index, (name, amount)) in [("Corner Bakery", "£4.20"), ("Harbour Kites", "£24.99"), ("Metro Transit", "£5.80")].enumerated() {
            let y = 0.57 - CGFloat(index) * 0.05
            runs += [tilted(name, 0.30, y, 0.22, 0.012, degrees: -13), tilted(amount, 0.62, y, 0.08, 0.012, degrees: -13),
                     tilted("09:1\(index) Shopping", 0.30, y - 0.018, 0.15, 0.009, degrees: -13)]
        }
        // An upright caption beside the phone, and a row's name cut by the picture's edge.
        let caption = ReadRun(text: "Bank better every day", boundingBox: CGRect(x: 0.2, y: 0.9, width: 0.6, height: 0.03),
                              bottomLeft: CGPoint(x: 0.2, y: 0.9), bottomRight: CGPoint(x: 0.8, y: 0.9),
                              topRight: CGPoint(x: 0.8, y: 0.93), topLeft: CGPoint(x: 0.2, y: 0.93))
        let cut = ReadRun(text: "lodafone", boundingBox: CGRect(x: 0, y: 0.3, width: 0.1, height: 0.012),
                          bottomLeft: CGPoint(x: 0, y: 0.3), bottomRight: CGPoint(x: 0.1, y: 0.3),
                          topRight: CGPoint(x: 0.1, y: 0.312), topLeft: CGPoint(x: 0, y: 0.312))
        let upright = ScreenshotParser.uprightRuns(runs + [caption, cut], pictureSize: size)
        XCTAssertFalse(upright.contains { $0.text == "Bank better every day" }, "the caption leans another way")
        XCTAssertFalse(upright.contains { $0.text == "lodafone" }, "cut by the picture's edge")
        for (name, amount) in [("Corner Bakery", "£4.20"), ("Harbour Kites", "£24.99"), ("Metro Transit", "£5.80")] {
            let a = upright.first { $0.text == name }!.boundingBox, b = upright.first { $0.text == amount }!.boundingBox
            XCTAssertEqual(a.midY, b.midY, accuracy: 0.003, "\(name) and its amount share a line again")
        }
        let items = ScreenshotParser.parse(pages: [upright], defaultCurrency: "GBP", now: day(2026, 11, 23), calendar: calendar)
        XCTAssertEqual(names(items), ["Corner Bakery", "Harbour Kites", "Metro Transit"], describe(items))
        XCTAssertTrue(items.allSatisfy { $0.renewalDate == day(2026, 11, 23) }, describe(items))
    }

    func testAnUprightScreenshotComesThroughUnchanged() {
        let box = CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.02)
        let run = ReadRun(text: "Corner Bakery", boundingBox: box, bottomLeft: CGPoint(x: 0.1, y: 0.5), bottomRight: CGPoint(x: 0.4, y: 0.5),
                          topRight: CGPoint(x: 0.4, y: 0.52), topLeft: CGPoint(x: 0.1, y: 0.52))
        XCTAssertEqual(ScreenshotParser.uprightRuns([run], pictureSize: CGSize(width: 1170, height: 2532)),
                       [ScreenshotParser.TextObservation(text: "Corner Bakery", boundingBox: box)])
    }

    // MARK: - E1 A list of charges, or of subscriptions

    func testAPageWithNoListShowsOnlyAServiceTheCatalogKnows() {
        // Savings goals: amounts, names and progress, but no list's heading, day, mark of money out or time.
        let goals = parse(StatementShot(inks: [StatementInk("Savers", y: 140, size: 40, bold: true),
                                               StatementInk("Total saved", y: 220, size: 26, muted: true), StatementInk("$2,000", y: 260, size: 44, bold: true)]
            + row("Holidays", "$800", y: 360, under: "of $3,000") + row("Rainy Day Pot", "$1,000", y: 480, under: "of $3,000")
            + row("New Bike", "$300", y: 600, under: "1 pending")), "USD")
        XCTAssertEqual(goals, [], describe(goals))
        // An account's overview: its pots are no rows, a known service's own row is one.
        let overview = parse(StatementShot(inks: [StatementInk("Accounts", y: 140, size: 40, bold: true)]
            + row("Everyday Account", "$1,384.00", y: 240) + row("Holiday Pot", "$300.00", y: 340) + row("Netflix", "$15.49", y: 440)), "USD")
        XCTAssertEqual(names(overview), ["Netflix"], describe(overview))
    }

    func testAListOfChargesIsShownByItsDaysItsMarksOrItsTimes() {
        let days = parse(StatementShot(inks: [StatementInk("Yesterday", y: 140, size: 26, muted: true)]
            + row("Corner Bakery", "$4.20", y: 200) + row("Harbour Kites", "$24.99", y: 300)), "USD")
        XCTAssertEqual(names(days), ["Corner Bakery", "Harbour Kites"], describe(days))
        let marks = parse(StatementShot(inks: row("Corner Bakery", "-$4.20", y: 200) + row("Harbour Kites", "-$24.99", y: 300)), "USD")
        XCTAssertEqual(names(marks), ["Corner Bakery", "Harbour Kites"], describe(marks))
        let times = parse(StatementShot(inks: row("Corner Bakery", "$4.20", y: 200, under: "08:12 Eating Out")
            + row("Harbour Kites", "$24.99", y: 320, under: "17:34 Shopping")), "USD")
        XCTAssertEqual(names(times), ["Corner Bakery", "Harbour Kites"], describe(times))
    }

    /// The account's title and balance above the first day, with buttons between, are no rows: the list starts at the day.
    func testWhatSitsAboveTheFirstDayWithNoRowAmongItIsNoRow() {
        let items = parse(StatementShot(inks: [StatementInk("Rainy Day Saver", y: 140, size: 26), StatementInk("$420", y: 200, size: 48, bold: true),
                                               StatementInk("Hide Saver", x: 130, y: 320, size: 26), StatementInk("Round Ups", x: 130, y: 380, size: 26),
                                               StatementInk("MON, 2 NOV", y: 460, size: 22, muted: true)]
            + row("Gadget Barn", "$399", y: 520, under: "9:41am, gadgetbarn.com")), "AUD")
        XCTAssertEqual(names(items), ["Gadget Barn"], describe(items))
        XCTAssertEqual(items.first?.renewalDate, day(2026, 11, 2), describe(items))
    }

    // MARK: - E2 A sentence is never a row

    func testASentenceIsNeverARow() {
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true)]
            + [StatementInk("You've spent $844 on rides with Zippy", y: 220, size: 26),
               StatementInk("$78 per month on oat lattes", y: 270, size: 26),
               StatementInk("With this budget, you'll save $200/mo.", y: 320, size: 26),
               StatementInk("$2,272 left", y: 370, size: 26), StatementInk("£18 spent at Harbour Kites", y: 420, size: 26)]
            + row("Corner Bakery", "-$4.20", y: 500)), "USD")
        XCTAssertEqual(names(items), ["Corner Bakery"], describe(items))
        for sentence in ["You've spent $844 on rides with Zippy", "$78 per month on oat lattes", "you'll save $200", "$2,272 left",
                         "$268 under", "out of $5,400 budgeted", "£45 paid at Café Lumière", "Total of $25,234 of $100,000"] {
            XCTAssertTrue(ScreenshotParser.isSentence(sentence), sentence)
        }
        for row in ["Netflix $15.49", "$15.49/mo", "$9.99 per month", "- £3.40", "$12.99 Monthly", "€13,99 EUR", "+$12.00", "1,850.00 CR"] {
            XCTAssertFalse(ScreenshotParser.isSentence(row), row)
        }
    }

    // MARK: - E3 A look-alike of the reader's money mark

    func testALookAlikeMarkIsTheReadersMoneyUnlessItIsAForeignAmountUnderAHomeOne() {
        let pounds = parse(StatementShot(inks: [StatementInk("Available balance", y: 140, size: 26), StatementInk("£411.00", y: 180, size: 44, bold: true),
                                                StatementInk("Today", y: 280, size: 24, muted: true)]
            + row("Corner Bakery", "- €3.40", y: 340) + row("Harbour Kites", "- €24.99", y: 440)), "GBP")
        XCTAssertEqual(names(pounds), ["Corner Bakery", "Harbour Kites"], describe(pounds))
        XCTAssertTrue(pounds.allSatisfy { $0.currency == "GBP" }, describe(pounds))
        // A charge abroad: the home amount, and the foreign one it was, under it.
        let abroad = parse(StatementShot(inks: [StatementInk("Today", y: 140, size: 24, muted: true)]
            + row("Café Lumière", "-£10.40", y: 200) + [StatementInk("€12.00", y: 240, size: 22, right: true, muted: true)]), "GBP")
        XCTAssertEqual(abroad.map(\.amount), [Decimal(string: "10.40")], describe(abroad))
        XCTAssertEqual(abroad.first?.currency, "GBP", describe(abroad))
        // Without the reader's own mark anywhere, a euro is a euro.
        let euros = parse(StatementShot(inks: [StatementInk("Today", y: 140, size: 24, muted: true)] + row("Corner Bakery", "- €3.40", y: 200)), "GBP")
        XCTAssertEqual(euros.first?.currency, "EUR", describe(euros))
        let readerInEuros = parse(StatementShot(inks: [StatementInk("Saldo", y: 140, size: 26), StatementInk("1.400,60 €", y: 180, size: 44, bold: true),
                                                       StatementInk("Hoy", y: 280, size: 24, muted: true)]
            + row("Panadería Sol", "-12,30 £", y: 340) + row("Librería Norte", "-8,95 £", y: 440)), "EUR")
        XCTAssertTrue(!readerInEuros.isEmpty && readerInEuros.allSatisfy { $0.currency == "EUR" }, describe(readerInEuros))
    }

    // MARK: - E4 A name looks like a name

    func testANameLooksLikeAName() {
        let latin: [ScreenshotParser.Script: Int] = [.latin: 30, .cyrillic: 1, .hangul: 1]
        for name in ["що", "of", "il", "day", "Min", "FEB", "$4,800/mo", "$420 어", "3 upcoming payments", "2 transactions"] {
            XCTAssertFalse(ScreenshotParser.looksLikeAName(name, scripts: latin), name)
        }
        for name in ["Corner Bakery", "Max", "S3 Storage", "North Lane"] {
            XCTAssertTrue(ScreenshotParser.looksLikeAName(name, scripts: latin), name)
        }
        XCTAssertTrue(ScreenshotParser.looksLikeAName("セブンマート", scripts: [.japaneseOrChinese: 4, .latin: 3]),
                      "a Japanese page's dates and headings are in kanji, its names in katakana")
        XCTAssertTrue(ScreenshotParser.looksLikeAName("نتفليكس", scripts: [.arabic: 15]))
    }

    // MARK: - E5 Money in; a row filed as a subscription

    /// Every amount unmarked, as an app that shows money in only by its colour: the words alone say which rows came in.
    func testMoneyComingInIsNeverARow() {
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true), StatementInk("Feb 21, 2026", y: 210, size: 24, muted: true)]
            + row("Early Pay ACH from ACME LOGISTICS", "$1,500.67", y: 260) + row("Transfer from Holiday Saver", "$100.00", y: 360)
            + row("Northwind Books", "$12.00", y: 460, under: "Match as refund of Feb 3") + row("Cash back earned", "$14.99", y: 580)
            + row("Rückerstattung Kaufhaus Nord", "$19.99", y: 680) + row("Corner Bakery", "$4.20", y: 780)), "USD")
        XCTAssertEqual(names(items), ["Corner Bakery"], describe(items))
    }

    func testARowTheBankFilesAsASubscriptionRepeats() {
        let items = parse(StatementShot(inks: [StatementInk("Yesterday", y: 140, size: 24, muted: true)]
            + row("Bundle Streamco", "£19.99", y: 200, under: "17:00 Subscriptions") + row("Corner Bakery", "£4.20", y: 320, under: "08:12 Eating Out")), "GBP")
        XCTAssertNil(items.first { $0.name == "Bundle Streamco" }?.doubt, describe(items))
        XCTAssertEqual(items.first { $0.name == "Corner Bakery" }?.doubt, .mayNotRepeat, describe(items))
    }

    // MARK: - A list that leaves its charges unmarked; a day's header with its total

    /// Money in carries "+", money out nothing and no money mark at all: the unmarked amounts are charges. A name read twice on
    /// its line (the logo's lettering beside it) is read once, and a count of rows is no row.
    func testUnmarkedAmountsAreChargesWhereMoneyInCarriesAPlus() {
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true)]
            + row("3 upcoming payments", "47.83", y: 220, under: "in 3 days") + row("Paycheck", "+1,992.03", y: 340)
            + row("Zippy Rides", "26.00", y: 460) + row("Metro Transit", "5.80", y: 560, under: "Travel charge for Monday")
            + row("Sam Lee", "+12.00", y: 680, under: "Thanks for dinner!")
            + [StatementInk("HARBOUR KITES", x: 60, y: 810, size: 10, bold: true)] + row("Harbour Kites", "185.00", y: 800)), "GBP")
        XCTAssertEqual(names(items), ["Harbour Kites", "Metro Transit", "Zippy Rides"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Zippy Rides" }?.amount, Decimal(string: "26.00"), describe(items))
        XCTAssertTrue(items.allSatisfy { $0.currency == "GBP" }, describe(items))
    }

    /// A day's header with its total in a column of its own dates the rows under it; the next day's header, below a row, is
    /// never that row's day, and its total is no row.
    func testADaysHeaderWithItsTotalDatesItsRowsAndTheNextHeaderIsNoRowsDay() {
        let items = parse(StatementShot(inks: [StatementInk("Spent this period", y: 140, size: 26), StatementInk("£182.20", y: 180, size: 44, bold: true),
                                               StatementInk("Saturday 29 August", y: 300, size: 28), StatementInk("£24.90", x: 40, y: 300, size: 28, right: true)]
            + [StatementInk("Root Cellar Grocer", x: 220, y: 380, size: 30, bold: true), StatementInk("£24.90", x: 80, y: 380, size: 30, right: true),
               StatementInk("19:21 Groceries", x: 220, y: 424, size: 24, muted: true),
               StatementInk("Wednesday 26 August", y: 520, size: 28), StatementInk("£12.25", x: 40, y: 520, size: 28, right: true)]), "GBP")
        XCTAssertEqual(names(items), ["Root Cellar Grocer"], describe(items))
        XCTAssertEqual(items.first?.renewalDate, day(2026, 8, 29), describe(items))
    }
}
