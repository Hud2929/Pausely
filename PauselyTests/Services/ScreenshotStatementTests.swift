import CoreGraphics
import XCTest
@testable import Pausely

/// Bank and card screens read by the screenshot parser (the corpus of 2026-11-28, `StatementCorpus`): feeds
/// with a running balance, statement tables of bare numbers, dates over groups of rows, balances and income
/// in six languages, the bank's own descriptors around a name, and how often a charge repeats. Above all:
/// every amount the parser returns is one of the screen's charges, never a balance or a deposit.
final class ScreenshotStatementTests: XCTestCase {

    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private var now: Date { day(2026, 11, 23) }

    private func parse(_ shot: StatementShot, _ currency: String, label: String) -> [ScreenshotParser.DetectedItem] {
        let items = ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: currency, now: now, calendar: calendar)
        print("CORPUS \(label): \(StatementCorpus.describe(items, calendar: calendar))")
        return items
    }

    private func describe(_ items: [ScreenshotParser.DetectedItem]) -> String {
        StatementCorpus.describe(items, calendar: calendar)
    }

    /// The invariant: every amount shown is one of the screen's charges.
    private func assertOnlyCharges(_ items: [ScreenshotParser.DetectedItem], _ charges: [String],
                                   file: StaticString = #filePath, line: UInt = #line) {
        let allowed = Set(charges.compactMap { Decimal(string: $0) })
        for item in items {
            guard let amount = item.amount else { continue }
            XCTAssertTrue(allowed.contains(amount), "\(item.name) shows \(amount), not a charge on the screen: \(describe(items))",
                          file: file, line: line)
        }
    }

    // MARK: - C1 A US feed: a running balance under each amount, dates over groups

    func testUSFeedReadsTheChargeNotTheBalanceUnderIt() {
        let items = parse(StatementCorpus.usFeed, "USD", label: "C1")
        assertOnlyCharges(items, ["15.49", "11.99", "5.25"])
        XCTAssertEqual(items.count, 3, describe(items))
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "15.49"), describe(items))
        XCTAssertEqual(netflix?.renewalDate, day(2026, 11, 19))
        XCTAssertNil(netflix?.doubt)
        XCTAssertEqual(netflix?.currencyAssumed, true, "a bare $ is the reader's own dollar")
        XCTAssertEqual(netflix?.periodAssumed, true, "nothing on a bank row says how often")
        let spotify = items.first { $0.name == "Spotify" }
        XCTAssertEqual(spotify?.amount, Decimal(string: "11.99"), describe(items))
        XCTAssertEqual(spotify?.renewalDate, day(2026, 11, 19), "the group's date is every row's date")
        XCTAssertNil(spotify?.doubt)
        let starbucks = items.first { $0.name.lowercased().hasPrefix("starbucks") }
        XCTAssertEqual(starbucks?.amount, Decimal(string: "5.25"), describe(items))
        XCTAssertEqual(starbucks?.renewalDate, day(2026, 11, 18))
        XCTAssertEqual(starbucks?.doubt, .mayNotRepeat, "two coffees on one day are not a subscription")
        XCTAssertNil(items.first { ["payroll", "balance", "checking"].contains(where: $0.name.lowercased().contains) }, describe(items))
    }

    // MARK: - C2 A statement table of bare numbers

    func testStatementTableReadsTheWithdrawalsColumnOnly() {
        let items = parse(StatementCorpus.canadianStatement, "CAD", label: "C2")
        assertOnlyCharges(items, ["16.49", "11.99", "24.99", "50.00"])
        XCTAssertEqual(Set(items.map(\.name)), ["Netflix", "Spotify", "Planet Fitness"], describe(items))
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "16.49"))
        XCTAssertEqual(netflix?.currency, "CAD")
        XCTAssertEqual(netflix?.renewalDate, day(2026, 11, 3))
        let spotify = items.first { $0.name == "Spotify" }
        XCTAssertEqual(spotify?.amount, Decimal(string: "11.99"))
        XCTAssertEqual(spotify?.renewalDate, day(2026, 11, 5))
        let gym = items.first { $0.name == "Planet Fitness" }
        XCTAssertEqual(gym?.amount, Decimal(string: "24.99"))
        XCTAssertEqual(gym?.renewalDate, day(2026, 11, 10))
        XCTAssertNil(gym?.doubt)
        XCTAssertEqual(gym?.frequency, .monthly)
        XCTAssertEqual(gym?.periodAssumed, false, "a month between its two charges says monthly")
        for item in items { XCTAssertEqual(item.currencyAssumed, true, "\(item.name): a bare number has no currency of its own") }
    }

    /// The same table cropped from its middle: no header names the columns, so the first number after a name is
    /// the charge, never the last, and the balances above and below show which row was money in.
    func testStatementCropWithoutAHeaderTakesTheFirstNumberAndKnowsADeposit() {
        let items = parse(StatementCorpus.canadianStatementCrop, "CAD", label: "X1 crop")
        assertOnlyCharges(items, ["16.49", "11.99", "24.99", "50.00"])
        XCTAssertEqual(Set(items.map(\.name)), ["Netflix", "Spotify", "Planet Fitness"], describe(items))
        XCTAssertEqual(items.first { $0.name == "Planet Fitness" }?.amount, Decimal(string: "24.99"))
    }

    // MARK: - C3 A card statement: two dates, one amount column, a payment marked CR

    func testCardStatementTakesTheTransactionDateAndSkipsThePayment() {
        let items = parse(StatementCorpus.cardStatement, "USD", label: "C3")
        assertOnlyCharges(items, ["16.49", "11.99", "43.17", "24.99"])
        XCTAssertEqual(items.count, 4, describe(items))
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "16.49"), describe(items))
        XCTAssertEqual(netflix?.renewalDate, day(2026, 11, 3), "the transaction date, not the posting date")
        let spotify = items.first { $0.name == "Spotify" }
        XCTAssertEqual(spotify?.amount, Decimal(string: "11.99"), describe(items))
        XCTAssertEqual(spotify?.renewalDate, day(2026, 11, 5))
        let amazon = items.filter { $0.name.lowercased().contains("amazon") || $0.name.lowercased().contains("amzn") }
        XCTAssertEqual(amazon.count, 1, describe(items))
        XCTAssertEqual(amazon.first?.amount, Decimal(string: "43.17"))
        XCTAssertEqual(amazon.first?.doubt, .mayNotRepeat)
        XCTAssertNil(items.first { $0.name.lowercased().contains("payment") || $0.name.lowercased().contains("thank") }, describe(items))
        let gym = items.first { $0.name == "Planet Fitness" }
        XCTAssertEqual(gym?.amount, Decimal(string: "24.99"), describe(items))
        XCTAssertEqual(gym?.renewalDate, day(2026, 11, 15))
    }

    // MARK: - C4 A UK feed: Today and Yesterday over groups, times of day under rows

    func testUKFeedDatesEveryRowFromItsGroupAndKeepsTimesOutOfNames() {
        let items = parse(StatementCorpus.ukFeed, "GBP", label: "C4")
        assertOnlyCharges(items, ["10.99", "32.40", "11.99", "8.99"])
        XCTAssertEqual(items.count, 4, describe(items))
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "10.99"))
        XCTAssertEqual(netflix?.renewalDate, day(2026, 11, 23))
        let tesco = items.first { $0.name.lowercased().hasPrefix("tesco") }
        XCTAssertEqual(tesco?.amount, Decimal(string: "32.40"))
        XCTAssertEqual(tesco?.doubt, .mayNotRepeat)
        XCTAssertEqual(tesco?.renewalDate, day(2026, 11, 22))
        let spotify = items.first { $0.name == "Spotify" }
        XCTAssertEqual(spotify?.amount, Decimal(string: "11.99"))
        XCTAssertEqual(spotify?.renewalDate, day(2026, 11, 22), "Yesterday holds every row under it")
        let prime = items.first { $0.name == "Amazon Prime" }
        XCTAssertEqual(prime?.amount, Decimal(string: "8.99"))
        XCTAssertEqual(prime?.renewalDate, day(2026, 11, 19))
        XCTAssertNil(items.first { $0.name.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) != nil }, describe(items))
        for item in items { XCTAssertEqual(item.currencyAssumed, false, "£ names its currency") }
    }

    // MARK: - C5 A German feed

    func testGermanFeedSkipsTheBalanceAndTheSalary() {
        let items = parse(StatementCorpus.germanFeed, "EUR", label: "C5")
        assertOnlyCharges(items, ["13.99", "11.99", "62.18"])
        XCTAssertEqual(items.count, 3, describe(items))
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "13.99"))
        XCTAssertEqual(netflix?.currency, "EUR")
        XCTAssertEqual(netflix?.renewalDate, day(2026, 11, 19))
        let spotify = items.first { $0.name == "Spotify" }
        XCTAssertEqual(spotify?.amount, Decimal(string: "11.99"))
        XCTAssertEqual(spotify?.renewalDate, day(2026, 11, 19))
        let rewe = items.first { $0.name.lowercased().hasPrefix("rewe") }
        XCTAssertEqual(rewe?.amount, Decimal(string: "62.18"))
        XCTAssertEqual(rewe?.doubt, .mayNotRepeat)
        XCTAssertEqual(rewe?.renewalDate, day(2026, 11, 18))
        XCTAssertNil(items.first { $0.name.lowercased().contains("kontostand") || $0.name.lowercased().contains("gehalt") })
    }

    // MARK: - C6 A French feed: the bank's descriptors in front of the names

    func testFrenchFeedStripsTheBanksDescriptors() {
        let items = parse(StatementCorpus.frenchFeed, "EUR", label: "C6")
        assertOnlyCharges(items, ["13.49", "11.99"])
        XCTAssertEqual(items.count, 2, describe(items))
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "13.49"), describe(items))
        XCTAssertNil(netflix?.doubt, "PRLV is a direct debit, and Netflix repeats")
        XCTAssertEqual(netflix?.renewalDate, day(2026, 11, 19))
        let spotify = items.first { $0.name == "Spotify" }
        XCTAssertEqual(spotify?.amount, Decimal(string: "11.99"), describe(items))
        XCTAssertEqual(spotify?.renewalDate, day(2026, 11, 18), "the card's own date beats the group's")
        XCTAssertNil(items.first { $0.name.lowercased().contains("solde") || $0.name.lowercased().contains("salaire") })
    }

    // MARK: - C7 Balances in Japanese, Arabic and Spanish

    func testBalancesInOtherLanguagesAreNeverRows() {
        let japanese = parse(StatementCorpus.japaneseBalance, "JPY", label: "C7 ja")
        XCTAssertEqual(japanese.map(\.name), ["Netflix"], describe(japanese))
        XCTAssertEqual(japanese.first?.amount, Decimal(1490))
        XCTAssertEqual(japanese.first?.currency, "JPY")
        let arabic = parse(StatementCorpus.arabicBalance, "SAR", label: "C7 ar")
        XCTAssertEqual(arabic.map(\.name), ["Netflix"], describe(arabic))
        XCTAssertEqual(arabic.first?.amount, Decimal(string: "49.99"))
        XCTAssertEqual(arabic.first?.currency, "SAR")
        let spanish = parse(StatementCorpus.spanishBalance, "EUR", label: "C7 es")
        XCTAssertEqual(spanish.map(\.name), ["Spotify"], describe(spanish))
        XCTAssertEqual(spanish.first?.amount, Decimal(string: "11.99"))
    }

    // MARK: - C8 A wallet: the place, then the day, under each row

    func testWalletSublinesAreNeverItems() {
        let items = parse(StatementCorpus.walletFeed, "USD", label: "C8")
        assertOnlyCharges(items, ["15.49", "24.99", "40.00"])
        XCTAssertEqual(items.count, 3, describe(items))
        XCTAssertEqual(items.first { $0.name == "Netflix" }?.renewalDate, day(2026, 11, 22), describe(items))
        XCTAssertEqual(items.first { $0.name == "Planet Fitness" }?.renewalDate, day(2026, 11, 15))
        let gym = items.first { $0.name == "Corner Gym" }
        XCTAssertEqual(gym?.amount, Decimal(string: "40.00"))
        XCTAssertEqual(gym?.renewalDate, day(2026, 11, 15), "the latest charge")
        XCTAssertNil(gym?.doubt, "the same charge a month apart repeats")
        XCTAssertEqual(gym?.frequency, .monthly)
        XCTAssertNil(items.first { ["los gatos", "brampton", "toronto"].contains(where: $0.name.lowercased().contains) }, describe(items))
    }

    // MARK: - C9 A US bank's descriptors

    func testDescriptorPrefixesAreStrippedAndSaySoWhenTheyRepeat() {
        let items = parse(StatementCorpus.descriptorFeed, "USD", label: "C9")
        assertOnlyCharges(items, ["40.00", "96.20", "4.87", "15.49"])
        XCTAssertEqual(items.count, 4, describe(items))
        let gym = items.first { $0.name == "Corner Gym" }
        XCTAssertEqual(gym?.amount, Decimal(string: "40.00"), describe(items))
        XCTAssertNil(gym?.doubt, "a recurring payment says it repeats")
        XCTAssertEqual(gym?.renewalDate, day(2026, 11, 19))
        let hydro = items.first { $0.name == "Hydro One" }
        XCTAssertEqual(hydro?.amount, Decimal(string: "96.20"), describe(items))
        XCTAssertEqual(hydro?.doubt, .aBill)
        let coffee = items.first { $0.name == "Tim Hortons" }
        XCTAssertEqual(coffee?.amount, Decimal(string: "4.87"), describe(items))
        XCTAssertEqual(coffee?.doubt, .mayNotRepeat)
        XCTAssertEqual(items.first { $0.name == "Netflix" }?.amount, Decimal(string: "15.49"), describe(items))
    }

    /// A bare "$" is a dollar: the reader's own when the reader's money is written with "$", the US dollar for anyone
    /// else (forty dollars are not forty riyals). "¥" is the yuan for a reader of yuan, else the yen. A bare number keeps
    /// the reader's money, and a statement whose header says "($)" holds dollars.
    func testADollarSignIsADollarWhateverTheReadersMoney() {
        func read(_ line: String, _ reader: String) -> ScreenshotParser.DetectedItem? {
            ScreenshotParser.parse(lines: ["Transactions", line], defaultCurrency: reader, now: now, calendar: calendar).first
        }
        for reader in ["EUR", "SAR", "JPY", "GBP"] {
            let netflix = read("Netflix  $15.49", reader)
            XCTAssertEqual(netflix?.currency, "USD", reader)
            XCTAssertEqual(netflix?.amount, Decimal(string: "15.49"), reader)
            XCTAssertEqual(netflix?.currencyAssumed, true, reader)
        }
        for reader in ["USD", "CAD", "MXN", "AUD"] {
            XCTAssertEqual(read("Netflix  $15.49", reader)?.currency, reader)
            XCTAssertEqual(read("Netflix  $15.49", reader)?.currencyAssumed, true)
        }
        XCTAssertEqual(read("Netflix  US$15.49", "CAD")?.currency, "USD", "a dollar that names itself")
        XCTAssertEqual(read("iCloud+  ¥30", "CNY")?.currency, "CNY")
        XCTAssertEqual(read("iCloud+  ¥400", "JPY")?.currency, "JPY")
        XCTAssertEqual(read("iCloud+  ¥400", "EUR")?.currency, "JPY")
        let crop = ScreenshotParser.parse(pages: [StatementCorpus.canadianStatementCrop.observations], defaultCurrency: "EUR",
                                          now: now, calendar: calendar)
        XCTAssertEqual(Set(crop.map(\.currency)), ["EUR"], "bare numbers are the reader's: \(describe(crop))")
        let table = ScreenshotParser.parse(pages: [StatementCorpus.canadianStatement.observations], defaultCurrency: "EUR",
                                           now: now, calendar: calendar)
        XCTAssertEqual(Set(table.map(\.currency)), ["USD"], "a header in ($): \(describe(table))")
        XCTAssertTrue(MoneyFormat.dollarSignCurrencies.isSuperset(of: ["USD", "CAD", "AUD", "NZD", "HKD", "SGD", "MXN", "TWD", "ARS", "CLP", "COP"]),
                      "\(MoneyFormat.dollarSignCurrencies.sorted())")
        XCTAssertTrue(MoneyFormat.dollarSignCurrencies.isDisjoint(with: ["EUR", "SAR", "JPY", "CNY", "BRL", "GBP", "AED", "INR"]))
        print("CORPUS A1 dollar-sign currencies: \(MoneyFormat.dollarSignCurrencies.sorted())")
    }

    /// A label in front of a merchant and a price on one line is a row ("Prélèvement NETFLIX 13,49 €"); a label alone
    /// stays a label.
    func testALabelInFrontOfANameIsARowAndALabelAloneIsNot() {
        let items = ScreenshotParser.parse(lines: ["Opérations", "Prélèvement NETFLIX  -13,49 €", "Lastschrift  -9,99 €", "Card payment"],
                                           defaultCurrency: "EUR", now: now, calendar: calendar)
        XCTAssertEqual(items.map(\.name), ["Netflix"], describe(items))
        XCTAssertEqual(items.first?.amount, Decimal(string: "13.49"))
    }

    /// Two figures on a bank row with their symbols: the one beside the name is the charge, the other the balance.
    func testABankRowWithItsBalanceBesideItTakesTheCharge() {
        let items = ScreenshotParser.parse(lines: ["Transactions", "Nov 19  NETFLIX.COM  -$15.49  $2,340.11"],
                                           defaultCurrency: "USD", now: now, calendar: calendar)
        XCTAssertEqual(items.map(\.name), ["Netflix"], describe(items))
        XCTAssertEqual(items.first?.amount, Decimal(string: "15.49"), describe(items))
    }

    /// French figures group thousands with a space: "1 450,00 €" is one thousand four hundred and fifty, not 450.
    func testASpaceBetweenThousandsIsPartOfTheNumber() {
        let items = ScreenshotParser.parse(lines: ["Opérations", "PRLV SEPA LOYER AGENCE MARTIN  -1 450,00 €"],
                                           defaultCurrency: "EUR", now: now, calendar: calendar)
        XCTAssertEqual(items.first?.amount, Decimal(string: "1450.00"), describe(items))
        XCTAssertEqual(items.first?.doubt, .aBill)
    }

    // MARK: - Shapes beyond the corpus that could put a wrong number on screen

    /// When Vision misses a row's amount, the running balance under it is still never its price.
    func testABalanceUnderAMissingAmountIsNeverThePrice() {
        let shot = StatementShot(inks: StatementCorpus.usFeed.inks.filter { !($0.text == "$15.49") })
        let items = parse(shot, "USD", label: "X5 amount missed")
        assertOnlyCharges(items, ["11.99", "5.25"])
        XCTAssertNil(items.first { $0.name == "Netflix" }?.amount, describe(items))
    }

    /// A balance's label on its own line, above or below its figure: the figure never goes to the page's title.
    func testABalanceOnTwoLinesIsNeverARowsPrice() {
        let above = StatementShot(inks: [
            StatementInk("Checking ...4821", y: 110, size: 46, bold: true),
            StatementInk("Available balance", y: 180, size: 26, muted: true),
            StatementInk("$2,340.11", y: 214, size: 44, bold: true),
            StatementInk("Nov 19, 2026", y: 330, size: 28, muted: true),
            StatementInk("NETFLIX.COM", y: 390, bold: true),
            StatementInk("$15.49", y: 390, right: true, bold: true),
        ])
        let below = StatementShot(inks: [
            StatementInk("Konto 4821", y: 110, size: 46, bold: true),
            StatementInk("2.341,55 €", y: 180, size: 44, bold: true),
            StatementInk("Kontostand", y: 236, size: 26, muted: true),
            StatementInk("19.11.2026", y: 330, size: 28, muted: true),
            StatementInk("Netflix", y: 390, bold: true),
            StatementInk("-13,99 €", y: 390, right: true, bold: true),
        ])
        let first = parse(above, "USD", label: "X6 label above")
        XCTAssertEqual(first.map(\.name), ["Netflix"], describe(first))
        assertOnlyCharges(first, ["15.49"])
        let second = parse(below, "EUR", label: "X6 label below")
        XCTAssertEqual(second.map(\.name), ["Netflix"], describe(second))
        assertOnlyCharges(second, ["13.99"])
    }

    /// A US checking statement in sections, each with its own "Date Description Amount" header: the rows under
    /// "Deposits and additions" are money in, whatever their words.
    func testAStatementsDepositSectionIsNeverCharges() {
        var inks = [StatementInk("DEPOSITS AND ADDITIONS", y: 200, size: 24, bold: true)]
        func header(_ y: CGFloat) -> [StatementInk] {
            [StatementInk("DATE", x: 56, y: y, size: 22, bold: true), StatementInk("DESCRIPTION", x: 210, y: y, size: 22, bold: true),
             StatementInk("AMOUNT", x: 56, y: y, size: 22, right: true, bold: true)]
        }
        func row(_ y: CGFloat, _ date: String, _ name: String, _ amount: String) -> [StatementInk] {
            [StatementInk(date, x: 56, y: y, size: 24), StatementInk(name, x: 210, y: y, size: 24),
             StatementInk(amount, x: 56, y: y, size: 24, right: true)]
        }
        inks += header(250) + row(300, "11/07", "ACME INC", "1,850.00") + row(350, "11/14", "ORIG CO NAME: GUSTO", "912.40")
        inks += [StatementInk("ELECTRONIC WITHDRAWALS", y: 450, size: 24, bold: true)]
        inks += header(500) + row(550, "11/03", "NETFLIX.COM", "16.49") + row(600, "11/05", "SPOTIFY USA", "11.99")
        let items = parse(StatementShot(dark: false, inks: inks), "USD", label: "X7 sections")
        assertOnlyCharges(items, ["16.49", "11.99"])
        XCTAssertEqual(Set(items.map(\.name)), ["Netflix", "Spotify"], describe(items))
    }

    /// Money in by its words on a US statement, even with no column to say so.
    func testDepositWordsOnAStatementRowAreMoneyIn() {
        let items = ScreenshotParser.parse(
            lines: ["Nov 14  ACME PAYROLL DIRECT DEP  1,850.00  4,163.07", "Nov 15  ZELLE FROM J SMITH  50.00  4,213.07",
                    "Nov 16  NETFLIX.COM  16.49  4,196.58"],
            defaultCurrency: "USD", now: now, calendar: calendar)
        assertOnlyCharges(items, ["16.49"])
        XCTAssertEqual(items.map(\.name), ["Netflix"], describe(items))
        // Without a balance beside them the words alone say so.
        let bare = ScreenshotParser.parse(
            lines: ["Nov 14  GUSTO PAYROLL DIR DEP  1,850.00", "Nov 15  ZELLE FROM J SMITH  50.00", "Nov 16  NETFLIX.COM  16.49"],
            defaultCurrency: "USD", now: now, calendar: calendar)
        assertOnlyCharges(bare, ["16.49"])
        XCTAssertEqual(bare.map(\.name), ["Netflix"], describe(bare))
    }

    /// The same row seen again in an overlapping screenshot is one charge, not two: a shop's row stays in doubt.
    func testTheSameRowInTwoOverlappingScreenshotsIsOneCharge() {
        let page = rowsPage([("Nov 19, 2026", "Corner Gym", "$40.00")])
        let items = ScreenshotParser.parse(pages: [page, page], defaultCurrency: "USD", now: now, calendar: calendar)
        XCTAssertEqual(items.count, 1, describe(items))
        XCTAssertEqual(items.first?.doubt, .mayNotRepeat, describe(items))
        XCTAssertEqual(items.first?.periodAssumed, true)
    }

    /// A statement with one signed amount column beside the balance: the minus is the charge, the rest money in.
    func testASignedAmountColumnBesideTheBalance() {
        var inks = [StatementInk("Date", x: 56, y: 300, size: 22, bold: true), StatementInk("Details", x: 210, y: 300, size: 22, bold: true),
                    StatementInk("Amount", x: 260, y: 300, size: 22, right: true, bold: true),
                    StatementInk("Balance", x: 56, y: 300, size: 22, right: true, bold: true)]
        let rows = [("Nov 03", "NETFLIX.COM", "-16.49", "2,325.06"), ("Nov 07", "ACME INC", "1,850.00", "4,175.06"),
                    ("Nov 10", "PLANET FITNESS", "-24.99", "4,150.07")]
        for (i, row) in rows.enumerated() {
            let y = 360 + CGFloat(i) * 56
            inks += [StatementInk(row.0, x: 56, y: y, size: 24), StatementInk(row.1, x: 210, y: y, size: 24),
                     StatementInk(row.2, x: 260, y: y, size: 24, right: true), StatementInk(row.3, x: 56, y: y, size: 24, right: true)]
        }
        let items = parse(StatementShot(dark: false, inks: inks), "CAD", label: "X8 signed column")
        assertOnlyCharges(items, ["16.49", "24.99"])
        XCTAssertEqual(Set(items.map(\.name)), ["Netflix", "Planet Fitness"], describe(items))
    }

    /// One amount column and no balance: a card prints its purchases plain and its payments with a minus, a bank
    /// account its debits with a minus and its deposits plain. Most rows are the charges; a tie is not read at all.
    /// A "Date | Description | Amount" table with no balance column.
    private func table(_ rows: [(String, String, String)]) -> StatementShot {
        var inks = [StatementInk("Date", x: 56, y: 300, size: 22, bold: true), StatementInk("Description", x: 210, y: 300, size: 22, bold: true),
                    StatementInk("Amount", x: 56, y: 300, size: 22, right: true, bold: true)]
        for (i, row) in rows.enumerated() {
            let y = 360 + CGFloat(i) * 56
            inks += [StatementInk(row.0, x: 56, y: y, size: 24), StatementInk(row.1, x: 210, y: y, size: 24),
                     StatementInk(row.2, x: 56, y: y, size: 24, right: true)]
        }
        return StatementShot(dark: false, inks: inks)
    }

    func testOneAmountColumnReadsTheSignMostRowsCarry() {
        let bank = parse(table([("Nov 03", "NETFLIX.COM", "-16.49"), ("Nov 05", "SPOTIFY USA", "-11.99"), ("Nov 07", "ACME INC", "1,850.00")]),
                         "USD", label: "X10 bank signs")
        assertOnlyCharges(bank, ["16.49", "11.99"])
        XCTAssertEqual(Set(bank.map(\.name)), ["Netflix", "Spotify"], describe(bank))
        let card = parse(table([("Nov 03", "NETFLIX.COM", "16.49"), ("Nov 05", "SPOTIFY USA", "11.99"), ("Nov 07", "ACME STORE", "-40.00"),
                                ("Nov 08", "PLANET FITNESS", "24.99")]),
                         "USD", label: "X10 card signs")
        assertOnlyCharges(card, ["16.49", "11.99", "24.99"])
        XCTAssertEqual(Set(card.map(\.name)), ["Netflix", "Spotify", "Planet Fitness"], describe(card))
        let tie = parse(table([("Nov 03", "NETFLIX.COM", "-16.49"), ("Nov 07", "ACME INC", "1,850.00")]), "USD", label: "X10 tie")
        XCTAssertEqual(tie.map(\.name), [], describe(tie))
    }

    /// A sign written after the amount ("16.49-", "16.49 DR", "16.49 DB") is a sign like a leading minus, and counts
    /// in the sign most rows carry; "CR" stays money back.
    func testTrailingSignMarksCountLikeALeadingMinus() {
        let trailingMinus = parse(table([("Nov 03", "NETFLIX.COM", "16.49-"), ("Nov 05", "SPOTIFY USA", "11.99-"),
                                         ("Nov 07", "ACME INC", "1,850.00")]), "USD", label: "P4 trailing minus")
        assertOnlyCharges(trailingMinus, ["16.49", "11.99"])
        XCTAssertEqual(Set(trailingMinus.map(\.name)), ["Netflix", "Spotify"], describe(trailingMinus))
        let marks = parse(table([("Nov 03", "NETFLIX.COM", "16.49 DR"), ("Nov 05", "SPOTIFY USA", "11.99 DB"),
                                 ("Nov 07", "ACME INC", "1,850.00 CR"), ("Nov 08", "ACME REBATE", "40.00")]), "USD", label: "P4 DR DB")
        assertOnlyCharges(marks, ["16.49", "11.99"])
        XCTAssertEqual(Set(marks.map(\.name)), ["Netflix", "Spotify"], describe(marks))
        let card = parse(table([("Nov 03", "NETFLIX.COM", "16.49"), ("Nov 05", "SPOTIFY USA", "11.99"), ("Nov 07", "PLANET FITNESS", "24.99"),
                                ("Nov 08", "ACME STORE", "40.00-")]), "USD", label: "P4 card credit")
        assertOnlyCharges(card, ["16.49", "11.99", "24.99"])
        XCTAssertEqual(Set(card.map(\.name)), ["Netflix", "Spotify", "Planet Fitness"], describe(card))
    }

    /// A Japanese statement: whole yen, no decimals, read by its header's columns.
    func testAJapaneseStatementTableInWholeYen() {
        var inks = ["日付", "摘要", "お引出し", "お預入れ", "残高"].enumerated().map { i, word in
            StatementInk(word, x: [56, 210, 400, 230, 56][i], y: 300, size: 22, right: i >= 2, bold: true)
        }
        let rows: [(String, String, String?, String?, String)] = [("11/03", "NETFLIX.COM", "1,490", nil, "120,000"),
                                                                ("11/05", "ACME KK", nil, "250,000", "370,000")]
        for (i, row) in rows.enumerated() {
            let y = 360 + CGFloat(i) * 56
            inks += [StatementInk(row.0, x: 56, y: y, size: 24), StatementInk(row.1, x: 210, y: y, size: 24),
                     StatementInk(row.4, x: 56, y: y, size: 24, right: true)]
            if let out = row.2 { inks.append(StatementInk(out, x: 400, y: y, size: 24, right: true)) }
            if let into = row.3 { inks.append(StatementInk(into, x: 230, y: y, size: 24, right: true)) }
        }
        let items = parse(StatementShot(dark: false, inks: inks), "JPY", label: "X9 yen table")
        XCTAssertEqual(items.map(\.name), ["Netflix"], describe(items))
        XCTAssertEqual(items.first?.amount, Decimal(1490))
        XCTAssertEqual(items.first?.currency, "JPY")
    }

    /// Which lines are a statement's header, in English, German, French, Spanish and Japanese, and which only look like one.
    func testStatementHeadersInFiveLanguagesAndLinesThatAreNot() {
        func header(_ text: String) -> Bool {
            let line = ScreenshotParser.clusterLines([.init(text: text, boundingBox: CGRect(x: 0.05, y: 0.5, width: 0.9, height: 0.02))])
            return ScreenshotParser.statementTable(in: line) != nil
        }
        for text in ["Date  Description  Withdrawals ($)  Deposits ($)  Balance ($)", "Trans Date  Post Date  Description  Amount ($)",
                     "Datum  Buchungstext  Betrag (EUR)  Saldo", "Date  Libellé  Débit  Crédit  Solde", "Fecha  Concepto  Importe  Saldo",
                     "日付  摘要  お引出し  お預入れ  残高"] {
            XCTAssertTrue(header(text), text)
        }
        for text in ["Credit card balance", "Recent transactions", "Direct debit · amount varies", "Available balance", "Transactions",
                     "Balance transfer offer", "Date  Description"] {
            XCTAssertFalse(header(text), text)
        }
    }

    /// French and German figures: a space between thousands, and where a day stands before the figure.
    func testSpaceGroupedFiguresAreReadWholeOrNotAtAll() {
        func amounts(_ text: String) -> [Decimal] { ScreenshotParser.statementMoneyFigures(in: text).map(\.money.amount) }
        XCTAssertEqual(amounts("Solde  1 204,33 €"), [Decimal(string: "1204.33")!])
        XCTAssertEqual(amounts("LOYER 1 450,00 €"), [Decimal(string: "1450.00")!])
        XCTAssertEqual(amounts("+2 150,00 €"), [Decimal(string: "2150.00")!])
        XCTAssertEqual(amounts("Netflix  13,99 €"), [Decimal(string: "13.99")!])
        XCTAssertEqual(amounts("Nov 03 204,33 €"), [], "a day or a thousand: not guessed")
    }

    // MARK: - C10 How often: the days between two charges

    /// One page holding every row, each row on its own page of one scan, or each in a scan of its own.
    private enum Delivery: CaseIterable { case onePage, pageEach, scanEach }

    private func rowsPage(_ rows: [(String, String, String)]) -> [ScreenshotParser.TextObservation] {
        var out: [ScreenshotParser.TextObservation] = []
        for (index, row) in rows.enumerated() {
            let y = 0.8 - CGFloat(index) * 0.06
            out.append(.init(text: row.0, boundingBox: CGRect(x: 0.05, y: y, width: 0.2, height: 0.018)))
            out.append(.init(text: row.1, boundingBox: CGRect(x: 0.30, y: y, width: 0.3, height: 0.018)))
            out.append(.init(text: row.2, boundingBox: CGRect(x: 0.80, y: y, width: 0.15, height: 0.018)))
        }
        return out
    }

    private func dateText(_ date: Date) -> String {
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "MMM d, yyyy"
        return format.string(from: date)
    }

    /// The same name seen in several rows, read as one page, as a page each in one scan, and as a scan each.
    private func sightings(_ rows: [(String, String, String)], _ delivery: Delivery) -> [ScreenshotParser.DetectedItem] {
        func parse(_ pages: [[(String, String, String)]]) -> [ScreenshotParser.DetectedItem] {
            ScreenshotParser.parse(pages: pages.map(rowsPage), defaultCurrency: "USD", now: now, calendar: calendar)
        }
        switch delivery {
        case .onePage: return parse([rows])
        case .pageEach: return parse(rows.map { [$0] })
        case .scanEach:
            var list = parse([[rows[0]]])
            for row in rows.dropFirst() { _ = ScreenshotParser.mergeBatch(parse([[row]]), into: &list, defaultCurrency: "USD") }
            return list
        }
    }

    private func sightings(_ first: (String, String, String), _ second: (String, String, String),
                           _ delivery: Delivery) -> [ScreenshotParser.DetectedItem] {
        sightings([first, second], delivery)
    }

    /// Rows of one name at one price, on these days back from 20 Nov 2026.
    private func charges(_ name: String, _ amount: String, daysBack: [Int]) -> [(String, String, String)] {
        daysBack.map { (dateText(calendar.date(byAdding: .day, value: -$0, to: day(2026, 11, 20))!), name, amount) }
    }

    func testTheDaysBetweenChargesSayHowOften() {
        // (name, days back of each charge, the period read, or nil when the doubt stays)
        let cases: [(String, [Int], BillingFrequency?)] = [
            ("Corner Gym", [0, 2], nil),
            // A shop twice a week or a fortnight apart is not a subscription; three times is.
            ("Corner Gym", [0, 7], nil), ("Corner Gym", [0, 14], nil),
            ("Corner Gym", [0, 7, 14], .weekly), ("Corner Gym", [0, 14, 28], .biweekly),
            ("Corner Gym", [0, 30], .monthly), ("Corner Gym", [0, 91], .quarterly),
            // A month missed on the screen does not break a monthly rhythm.
            ("Corner Gym", [0, 30, 91], .monthly),
            // A known subscription service needs only two.
            ("Planet Fitness", [0, 7], .weekly), ("Planet Fitness", [0, 14], .biweekly)
        ]
        for delivery in Delivery.allCases {
            for (name, daysBack, frequency) in cases {
                let items = sightings(charges(name, "$40.00", daysBack: daysBack), delivery)
                let label = "C10 \(delivery) \(name) \(daysBack)"
                print("CORPUS \(label): \(describe(items))")
                XCTAssertEqual(items.count, 1, "\(label): \(describe(items))")
                let item = items.first
                XCTAssertEqual(item?.renewalDate, day(2026, 11, 20), label)
                XCTAssertEqual(item?.amount, Decimal(string: "40.00"), label)
                if let frequency {
                    XCTAssertNil(item?.doubt, "\(label): \(describe(items))")
                    XCTAssertEqual(item?.frequency, frequency, "\(label): \(describe(items))")
                    XCTAssertEqual(item?.periodAssumed, false, label)
                } else {
                    XCTAssertEqual(item?.doubt, .mayNotRepeat, "\(label): not a rhythm: \(describe(items))")
                    XCTAssertEqual(item?.periodAssumed, true, label)
                }
            }
            let prime = sightings(("Nov 20, 2026", "Amazon Prime", "$139.00"), ("Nov 20, 2025", "Amazon Prime", "$139.00"), delivery)
            print("CORPUS C10 \(delivery) Amazon Prime a year apart: \(describe(prime))")
            XCTAssertEqual(prime.first?.frequency, .yearly, "\(delivery): \(describe(prime))")
            XCTAssertEqual(prime.first?.periodAssumed, false, "\(delivery)")
            // No dates on either row: the same screenshot twice, or two that overlap, look just like a repeat.
            let undated = sightings(("", "Corner Gym", "$40.00"), ("", "Corner Gym", "$40.00"), delivery)
            print("CORPUS C10 \(delivery) undated: \(describe(undated))")
            XCTAssertEqual(undated.count, 1, describe(undated))
            XCTAssertEqual(undated.first?.doubt, .mayNotRepeat, "\(delivery): \(describe(undated))")
        }
    }

    /// Two months between the same charge: it repeats, but no billing period here is "every two months", so the
    /// period stays a guess (the amount is never halved: it is the charge on the screen).
    func testTwoMonthsBetweenChargesRepeatsWithThePeriodStillAGuess() {
        for delivery in Delivery.allCases {
            let items = sightings(("Nov 20, 2026", "Corner Gym", "$40.00"), ("Sep 20, 2026", "Corner Gym", "$40.00"), delivery)
            print("CORPUS C10 \(delivery) 61 days: \(describe(items))")
            XCTAssertNil(items.first?.doubt, "\(delivery): \(describe(items))")
            XCTAssertEqual(items.first?.amount, Decimal(string: "40.00"))
            XCTAssertEqual(items.first?.frequency, .monthly)
            XCTAssertEqual(items.first?.periodAssumed, true)
        }
    }

    func testAPeriodReadOrNotIsRecorded() {
        let once = ScreenshotParser.parse(pages: [rowsPage([("Nov 20, 2026", "Netflix", "$15.49")])],
                                          defaultCurrency: "USD", now: now, calendar: calendar)
        print("CORPUS C10 Netflix once: \(describe(once))")
        XCTAssertEqual(once.first?.frequency, .monthly)
        XCTAssertEqual(once.first?.periodAssumed, true, "nothing said how often: monthly is a guess")
        let yearly = ScreenshotParser.parse(pages: [rowsPage([("Nov 20, 2026", "Amazon Prime", "$139.00/yr")])],
                                            defaultCurrency: "USD", now: now, calendar: calendar)
        print("CORPUS C10 Amazon Prime /yr: \(describe(yearly))")
        XCTAssertEqual(yearly.first?.frequency, .yearly)
        XCTAssertEqual(yearly.first?.periodAssumed, false)

        // A later scan that reads the period clears the guess.
        var list = ScreenshotParser.parse(pages: [rowsPage([("Nov 20, 2026", "Amazon Prime", "$139.00")])],
                                          defaultCurrency: "USD", now: now, calendar: calendar)
        XCTAssertEqual(list.first?.periodAssumed, true)
        _ = ScreenshotParser.mergeBatch(yearly, into: &list, defaultCurrency: "USD")
        XCTAssertEqual(list.first?.frequency, .yearly, describe(list))
        XCTAssertEqual(list.first?.periodAssumed, false)
    }

    // MARK: - C11 Names that look like descriptors but are not

    func testNamesWithDigitsAndPlusSignsKeepTheirNames() {
        let feed = ScreenshotParser.parse(
            lines: ["Transactions", "Microsoft 365 Family  €99.00", "7-Eleven  $6.40", "1Password  $2.99", "Apple One  $19.95",
                    "Disney+  $159.99", "Paramount+  $11.99"],
            defaultCurrency: "USD", now: now, calendar: calendar)
        print("CORPUS C11 feed: \(describe(feed))")
        let statement = ScreenshotParser.parse(
            lines: ["Transactions", "Nov 19  MICROSOFT 365  $9.99", "Nov 18  7-ELEVEN  $6.40", "Nov 17  1PASSWORD  $2.99",
                    "Nov 16  APPLE ONE  $19.95", "Nov 15  PARAMOUNT+  $11.99"],
            defaultCurrency: "USD", now: now, calendar: calendar)
        print("CORPUS C11 statement: \(describe(statement))")
        func amount(_ items: [ScreenshotParser.DetectedItem], _ name: String) -> Decimal? { items.first { $0.name == name }?.amount }
        XCTAssertEqual(feed.first { $0.name.hasPrefix("Microsoft 365") }?.amount, Decimal(string: "99.00"), describe(feed))
        XCTAssertEqual(amount(feed, "7-Eleven"), Decimal(string: "6.40"), describe(feed))
        XCTAssertEqual(amount(feed, "1Password"), Decimal(string: "2.99"), describe(feed))
        XCTAssertEqual(amount(feed, "Apple One"), Decimal(string: "19.95"), describe(feed))
        XCTAssertEqual(amount(feed, "Disney+"), Decimal(string: "159.99"), describe(feed))
        XCTAssertEqual(amount(feed, "Paramount+"), Decimal(string: "11.99"), describe(feed))
        XCTAssertEqual(feed.count, 6, describe(feed))
        XCTAssertEqual(amount(statement, "Microsoft 365"), Decimal(string: "9.99"), describe(statement))
        XCTAssertEqual(amount(statement, "7-Eleven"), Decimal(string: "6.40"), describe(statement))
        XCTAssertEqual(amount(statement, "1Password"), Decimal(string: "2.99"), describe(statement))
        XCTAssertEqual(amount(statement, "Apple One"), Decimal(string: "19.95"), describe(statement))
        XCTAssertEqual(amount(statement, "Paramount+"), Decimal(string: "11.99"), describe(statement))
        XCTAssertEqual(statement.count, 5, describe(statement))
    }

    // MARK: - C13 Speed

    func testTenPagesOfFortyStatementRowsParseInUnderASecond() {
        let merchants = ["NETFLIX.COM 866-579-7172 CA", "SPOTIFY P2A1B3C4D5", "CORNER STORE 0421 TORONTO ON", "PLANET FITNESS BRAMPTON ON",
                         "POS PURCHASE TIM HORTONS #1234", "AMZN Mktp CA*2K4LP0QW3", "SHELL C08471 OAKVILLE ON", "INTERAC E-TRANSFER SENT"]
        var pages: [[ScreenshotParser.TextObservation]] = []
        var withdrawals: [String] = []
        for page in 0..<10 {
            var inks = StatementCorpus.canadianStatementHeader(y: 120, size: 20)
            for row in 0..<40 {
                let y = 170 + CGFloat(row) * 48
                let dayOfMonth = 1 + (page * 40 + row) % 28
                inks.append(StatementInk(String(format: "Oct %02d", dayOfMonth), x: 56, y: y, size: 20))
                inks.append(StatementInk(merchants[(page + row) % merchants.count], x: 210, y: y, size: 20))
                let withdrawal = String(format: "%d.%02d", 3 + row, (row * 7) % 100)
                withdrawals.append(withdrawal)
                inks.append(StatementInk(withdrawal, x: 370, y: y, size: 20, right: true))
                inks.append(StatementInk(String(format: "%d,%03d.%02d", 2 + page, 100 + row * 11, row), x: 56, y: y, size: 20, right: true))
            }
            pages.append(StatementShot(height: 2200, dark: false, inks: inks).observations)
        }
        let start = Date()
        let items = ScreenshotParser.parse(pages: pages, defaultCurrency: "CAD", now: now, calendar: calendar)
        let elapsed = Date().timeIntervalSince(start)
        print("CORPUS C13: 400 rows in \(String(format: "%.3f", elapsed)) s, \(items.count) items")
        XCTAssertLessThan(elapsed, 1.0)
        assertOnlyCharges(items, withdrawals)
        XCTAssertNotNil(items.first { $0.name == "Netflix" }, describe(items))
        XCTAssertNotNil(items.first { $0.name == "Planet Fitness" }, describe(items))
    }

    // MARK: - "BP": a bill payment on a coded page, a petrol brand anywhere else

    func testBPIsABillPaymentOnlyOnAPageOfPaymentCodes() {
        func words(_ item: ScreenshotParser.DetectedItem?) -> [String] {
            item?.name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) ?? []
        }
        let petrol = parse(StatementShot(inks: [
            StatementInk("Nov 19, 2026", y: 200, size: 28, muted: true),
            StatementInk("BP CONNECT 1234", y: 260, bold: true), StatementInk("-£45.20", y: 260, right: true),
            StatementInk("TESCO STORES", y: 360, bold: true), StatementInk("-£12.30", y: 360, right: true),
        ]), "GBP", label: "BP uncoded")
        let station = petrol.first { $0.amount == Decimal(string: "45.20") }
        XCTAssertTrue(words(station).contains("bp"), "no row carries a code, so BP is the brand: \(describe(petrol))")
        let coded = parse(StatementShot(inks: [
            StatementInk("Nov 19, 2026", y: 200, size: 28, muted: true),
            StatementInk("DD NETFLIX.COM", y: 260, bold: true), StatementInk("-£10.99", y: 260, right: true),
            StatementInk("BP MR A SMITH", y: 360, bold: true), StatementInk("-£250.00", y: 360, right: true),
        ]), "GBP", label: "BP coded")
        let payment = coded.first { $0.amount == Decimal(string: "250.00") }
        XCTAssertNotNil(payment, describe(coded))
        XCTAssertFalse(words(payment).contains("bp"), "a DD row codes the page, so BP is a bill payment: \(describe(coded))")
        XCTAssertEqual(coded.first { $0.name == "Netflix" }?.amount, Decimal(string: "10.99"), describe(coded))
    }
}
