import CoreGraphics
import XCTest
@testable import Pausely

/// Rules for a bank's rows (2026-11-28): a known service named anywhere in a row (G1), money out and money in read from a
/// page's marks together (G2), an amount behind a misread mark (G3), Indian grouping read whole (G4), the guards on G1 (G5
/// to G8), the furniture a mainstream app draws around its rows (the fifth batch), and where its list starts (G9).
final class ScreenshotBankRowTests: XCTestCase {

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

    private func parse(_ shot: StatementShot, _ currency: String, label: String) -> [Item] {
        let items = ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: currency, now: day(2026, 11, 23), calendar: calendar)
        print("BANKROW \(label): \(describe(items))")
        return items
    }

    private func at(_ items: [Item], _ amount: String) -> Item? { items.first { $0.amount == Decimal(string: amount) } }

    // MARK: - G1 A known service named anywhere in a bank's row

    /// The rows both cold batches failed on, as they were first read: each names its service, and this rule alone finds it.
    func testAServiceInsideABanksWordsIsFoundByItsOwnWords() {
        let rows = ["Dd Netflix": "Netflix", "Netflix.com Melbourne AU": "Netflix", "Spotify P1A2B3 Sydney AU": "Spotify",
                    "Netflix Mexico": "Netflix", "UPI/NETFLIX COM/netflix@icici": "Netflix", "Ach D- Spotify India": "Spotify",
                    "OPENAI *CHATGPT SUBSCR": "ChatGPT"]
        for (row, service) in rows {
            XCTAssertEqual(ScreenshotParser.serviceInRow(row), service, row)
        }
    }

    func testAShopThatAlsoSellsOneOffThingsIsNotASubscriptionByItsName() {
        for row in ["AMAZON MKTPLACE PMTS", "UBER *TRIP HELP.UBER.COM", "WALMART SUPERCENTER #1234", "EBAY O*12-34567"] {
            XCTAssertNil(ScreenshotParser.serviceInRow(row), row)
        }
    }

    func testAShortOneWordNameIsAServiceOnlyWhenItIsTheWholeName() {
        for row in ["MAX MUSTERMANN", "OFFICE MAX 0123", "BLUE SKY STUDIOS", "SKY DIGITAL"] {
            XCTAssertNil(ScreenshotParser.serviceInRow(row), row)
        }
    }

    func testANameWrittenWithAPlusNeedsThePlusOrTheWordPlus() {
        XCTAssertEqual(ScreenshotParser.serviceInRow("DISNEY PLUS"), "Disney+")
        XCTAssertEqual(ScreenshotParser.serviceInRow("DISNEY+ 888-905-7888"), "Disney+")
        XCTAssertNil(ScreenshotParser.serviceInRow("DISNEY STORE 0042"))
        XCTAssertNil(ScreenshotParser.serviceInRow("WALMART SUPERCENTER"))
    }

    func testTheLongestNameWins() {
        XCTAssertEqual(ScreenshotParser.serviceInRow("CHATGPT PLUS SUBSCRIPTION"), "ChatGPT Plus", "the whole name, not its core")
        XCTAssertEqual(ScreenshotParser.serviceInRow("GOOGLE YOUTUBE PREMIUM"), "YouTube Premium")
    }

    /// On a page, the row takes the catalog's name and counts as likely; a refund naming the same service is not a row.
    func testARowNamingAServiceIsLikelyAndMoneyInNamingOneIsNoRow() {
        let items = parse(StatementShot(inks: [
            StatementInk("Nov 19, 2026", y: 200, size: 28, muted: true),
            StatementInk("XYZ 4471 NETFLIX.COM MELBOURNE AU", y: 260, bold: true), StatementInk("-$15.49", y: 260, right: true),
            StatementInk("REFUND SPOTIFY P0000 SYDNEY AU", y: 360, bold: true), StatementInk("+$11.99", y: 360, right: true),
        ]), "AUD", label: "G1 page")
        let netflix = items.first { $0.name == "Netflix" }
        XCTAssertEqual(netflix?.amount, Decimal(string: "15.49"), describe(items))
        XCTAssertNil(netflix?.doubt, "a service the catalog knows counts as likely: \(describe(items))")
        XCTAssertNil(items.first { $0.name.lowercased().contains("spotify") }, "money in is never a row: \(describe(items))")
    }

    // MARK: - G2 Money out and money in by the page's marks

    private func usParenthesesFeed(plus extra: (String, String)) -> StatementShot {
        StatementShot(inks: StatementHoldout.usParenthesesFeed.inks + [
            StatementInk("Nov 16", x: 56, y: 690, size: 30, muted: true),
            StatementInk(extra.0, x: 220, y: 690, size: 30, bold: true),
            StatementInk(extra.1, x: 56, y: 690, size: 30, right: true),
        ])
    }

    func testOnABracketedPageAnUnmarkedAmountIsMoneyIn() {
        let transfer = parse(usParenthesesFeed(plus: ("TRANSFER FROM SAVINGS", "$500.00")), "USD", label: "G2 transfer")
        XCTAssertNil(at(transfer, "500.00"), describe(transfer))
        // Nothing in its words says money in: only the page's marks do.
        let deposit = parse(usParenthesesFeed(plus: ("ACME CORP", "$1,200.00")), "USD", label: "G2 plain")
        XCTAssertNil(at(deposit, "1200.00"), describe(deposit))
        XCTAssertEqual(at(deposit, "15.99")?.renewalDate, day(2026, 11, 21), "the bracketed charges are still read: \(describe(deposit))")
        XCTAssertEqual(at(deposit, "44.00")?.name, "Peloton", describe(deposit))
    }

    /// A card's page where every charge is unmarked and only the payment has a minus: unchanged.
    func testACardPageOfUnmarkedChargesIsUnchanged() {
        let items = parse(StatementHoldout.cardApp, "USD", label: "G2 card")
        XCTAssertEqual(Set(items.compactMap(\.amount)), Set(["20.00", "59.99", "14.99", "18.32"].compactMap { Decimal(string: $0) }),
                       describe(items))
    }

    // MARK: - G3 An amount behind a misread mark

    func testOnAMisreadPageAnAmountBehindOneStrayMarkIsRead() {
        let read = StatementHoldout.indianBankApp.inks.map { ink -> StatementInk in
            let misread = ["₹649.00 Dr": "$649.00 Dr", "₹412.00 Dr": "S412.00 Dr", "₹1,25,000.00 Cr": "₴1,25,000.00 Cr",
                           "₹119.00 Dr": "$119.00 Dr", "₹5,000.00 Dr": "·5,000.00 Dr"][ink.text]
            return StatementInk(misread ?? ink.text, x: ink.x, y: ink.y, size: ink.size, right: ink.right, muted: ink.muted, bold: ink.bold)
        }
        let items = parse(StatementShot(inks: read), "INR", label: "G3 B4 as read")
        let swiggy = items.first { $0.name.lowercased().contains("swiggy") }
        XCTAssertEqual(swiggy?.amount, Decimal(string: "412.00"), describe(items))
        XCTAssertEqual(swiggy?.currency, "INR", describe(items))
        XCTAssertEqual(swiggy?.currencyAssumed, true, describe(items))
        let charges = Set(["649.00", "412.00", "119.00", "5000.00"].compactMap { Decimal(string: $0) })
        XCTAssertTrue(items.allSatisfy { $0.amount.map(charges.contains) ?? true }, describe(items))
    }

    func testOnACleanPageANameStartingWithALetterAndDigitIsUnchanged() {
        let items = parse(StatementShot(inks: [
            StatementInk("NETFLIX.COM", y: 200, bold: true), StatementInk("$15.49", y: 200, right: true),
            StatementInk("S3 STORAGE", y: 300, bold: true), StatementInk("$4.00", y: 300, right: true),
            StatementInk("SPOTIFY USA", y: 400, bold: true), StatementInk("$11.99", y: 400, right: true),
        ]), "USD", label: "G3 clean")
        let storage = at(items, "4.00")
        XCTAssertEqual(storage?.name, "S3 Storage", describe(items))
        XCTAssertEqual(storage?.currency, "USD", describe(items))
        XCTAssertEqual(ScreenshotParser.readingStrayMarks("S412.00 Dr", as: "INR"), "₹412.00 Dr")
    }

    // MARK: - G4 Indian grouping read whole

    func testIndianGroupingIsReadWholeOrNotAtAll() {
        let items = parse(StatementShot(inks: [
            StatementInk("22 Nov 2026", y: 200, size: 28, muted: true),
            StatementInk("NEFT DELHI PUBLIC SCHOOL FEES", y: 260, size: 30, bold: true),
            StatementInk("₹1,25,000.00 Dr", y: 260, size: 30, right: true),
            StatementInk("UPI/NETFLIX COM/netflix@icici", y: 360, size: 30, bold: true),
            StatementInk("₹649.00 Dr", y: 360, size: 30, right: true),
        ]), "INR", label: "G4")
        for wrong in ["25000", "1.25", "25", "125"] {
            XCTAssertNil(at(items, wrong), "never \(wrong): \(describe(items))")
        }
        XCTAssertEqual(at(items, "125000")?.currency, "INR", "read whole: \(describe(items))")
        XCTAssertEqual(ScreenshotParser.statementMoneyFigures(in: "₹1,25,000.00 Dr").map(\.money.amount), [Decimal(125_000)])
    }

    // MARK: - G5 After a service's name, only what banks add

    /// Pandora, Medium, Tidal, Peacock and Crave are all names the catalog has; here each is a word in another business's.
    func testAServiceNameFollowedByAnotherBusinesssWordsIsNotTheService() {
        for row in ["PANDORA JEWELRY 0412", "MEDIUM PIZZA CO", "TIDAL WAVE CAR WASH", "PEACOCK ALLEY RESTAURANT", "CRAVE BURGER BAR"] {
            XCTAssertNil(ScreenshotParser.serviceInRow(row), row)
        }
    }

    func testWhatBanksAddAfterANameStillFindsTheService() {
        XCTAssertEqual(ScreenshotParser.serviceInRow("RECIBO NETFLIX INTERNATIONAL B.V."), "Netflix")
        XCTAssertEqual(ScreenshotParser.serviceInRow("PRLV SEPA DEEZER PREMIUM").map { $0.hasPrefix("Deezer") }, true)
        XCTAssertEqual(ScreenshotParser.serviceInRow("AUDIBLE UK ADBL.CO/PYMT"), "Audible")
        XCTAssertEqual(ScreenshotParser.serviceInRow("NETFLIX.COM LOS GATOS CA"), "Netflix", "a town in front of a region code")
    }

    // MARK: - G6 Names in Japanese and Arabic

    func testJapaneseAndArabicNamesAreTheCatalogsServices() {
        let items = parse(StatementHoldout.japaneseBankActivity, "JPY", label: "G6 C2")
        XCTAssertEqual(at(items, "1490")?.name, "Netflix", describe(items))
        XCTAssertNil(at(items, "1490")?.doubt, describe(items))
        XCTAssertEqual(at(items, "600")?.name, "Amazon Prime", describe(items))
        XCTAssertNil(at(items, "600")?.doubt, describe(items))
        let catalog = MerchantCatalog.builtin.extending(with: CatalogData.entries.map { ($0.name, $0.category.displayName, $0.cancellationURL) })
        XCTAssertEqual(ScreenshotParser.resolveService("ﾈｯﾄﾌﾘｯｸｽ", catalog: catalog).name, "Netflix", "half-width katakana")
        XCTAssertEqual(ScreenshotParser.resolveService("نتفليكس", catalog: catalog).name, "Netflix")
        XCTAssertEqual(ScreenshotParser.resolveService("يوتيوب بريميوم", catalog: catalog).name, "YouTube Premium")
        // The catalog has Shahid since 2026-11-29, so B5's row "شاهد VIP" names the service (G1), no longer a name kept as read.
        XCTAssertEqual(ScreenshotParser.serviceInRow("شاهد VIP"), "Shahid")
    }

    // MARK: - G7 Short capitals stay capitals

    func testShortCapitalWordsKeepTheirCapitalsInATitleCasedName() {
        XCTAssertEqual(ScreenshotParser.cleanCandidateServiceName("NOW TV MEMBERSHIP LONDON")?.name, "Now TV Membership London")
        XCTAssertEqual(ScreenshotParser.cleanCandidateServiceName("شاهد VIP")?.name, "شاهد VIP")
        XCTAssertEqual(ScreenshotParser.cleanCandidateServiceName("セブン銀行ATM")?.name, "セブン銀行ATM")
    }

    // MARK: - G8 A service that shares its name with a shop or an ordinary word

    func testEverySharedNameIsInTheCatalog() {
        let catalog = MerchantCatalog.builtin.extending(with: CatalogData.entries.map { ($0.name, $0.category.displayName, $0.cancellationURL) })
        for name in ScreenshotParser.sharedNames {
            // The catalog's own entries, and the profiles built from them (a name under four letters is an entry only).
            XCTAssertTrue(catalog.profiles.contains { $0.displayName == name } || CatalogData.entries.contains { $0.name == name },
                          "\(name) is not in the catalog")
        }
    }

    private func oneRow(_ descriptor: String, _ amount: String = "$24.99") -> Item? {
        parse(StatementShot(inks: [
            StatementInk("Nov 19, 2026", y: 200, size: 28, muted: true),
            StatementInk(descriptor, y: 260, size: 30, bold: true), StatementInk(amount, y: 260, size: 30, right: true),
        ]), "USD", label: "G8 \(descriptor)").first
    }

    func testASharedNameWithATownOrAStoreNumberIsTheShop() {
        for descriptor in ["PANDORA 1234 NEW YORK NY", "PANDORA JEWELRY NY", "TIDAL WAVE CAR WASH TX", "PEACOCK ALLEY RESTAURANT NY",
                           "MEDIUM RARE STEAKHOUSE CHICAGO IL"] {
            let item = oneRow(descriptor)
            XCTAssertNotNil(item, descriptor)
            guard let item else { continue }
            XCTAssertFalse(ScreenshotImportSupport.isLikely(item), "\(descriptor) is a shop: \(describe([item]))")
            XCTAssertFalse(ScreenshotImportSupport.startsTicked(item, existing: nil, keptForLater: false), descriptor)
        }
    }

    func testASharedNameWithWordsThatSaySubscriptionIsTheService() {
        let services = ["MEDIUM.COM SAN FRANCISCO CA": "Medium", "PEACOCK PREMIUM": "Peacock", "TIDAL MUSIC SUBSCRIPTION": "Tidal",
                        "APL*PANDORA": "Pandora", "AUDIBLE UK ADBL.CO/PYMT": "Audible", "DISCORD* NITRO MONTHLY": "Discord",
                        "NETFLIX.COM LOS GATOS CA": "Netflix", "SPOTIFY P1A2B3 NEW YORK NY": "Spotify"]
        for (descriptor, service) in services {
            let item = oneRow(descriptor)
            XCTAssertTrue(item?.name.hasPrefix(service) == true, "\(descriptor) is \(service): \(item.map { describe([$0]) } ?? "nothing")")
            XCTAssertTrue(item.map(ScreenshotImportSupport.isLikely) == true, "\(descriptor) is likely: \(item.map { describe([$0]) } ?? "nothing")")
        }
    }

    // MARK: - A screen's furniture around a bank's rows (the fifth batch)

    private func row(_ name: String, _ amount: String, y: CGFloat, under: String? = nil, initial: String? = nil) -> [StatementInk] {
        [StatementInk(name, x: initial == nil ? 56 : 140, y: y, size: 30, bold: true), StatementInk(amount, y: y, size: 30, right: true)]
            + (initial.map { [StatementInk($0, x: 56, y: y, size: 30, bold: true)] } ?? [])
            + (under.map { [StatementInk($0, x: initial == nil ? 56 : 140, y: y + 46, size: 26, muted: true)] } ?? [])
    }

    private func labelled(_ label: String, _ figure: String, y: CGFloat) -> [StatementInk] {
        [StatementInk(label, y: y, size: 30), StatementInk(figure, y: y, size: 30, right: true)]
    }

    private func amounts(_ items: [Item]) -> Set<Decimal> { Set(items.compactMap(\.amount)) }

    func testAnAccountsLabelledFiguresAreNeverRows() {
        let items = parse(StatementShot(inks: labelled("Current balance", "£842.10", y: 160) + labelled("Credit limit", "£2,000.00", y: 220)
            + labelled("Amount due", "£120.00", y: 280) + labelled("Due date", "28 Dec", y: 340)
            + [StatementInk("21 Nov", y: 460, size: 26, muted: true)]
            + row("SPOTIFY UK", "£11.99", y: 520) + row("DELIVEROO", "£23.40", y: 600)), "GBP", label: "E rule labels")
        XCTAssertEqual(amounts(items), Set(["11.99", "23.40"].compactMap { Decimal(string: $0) }), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 12, 28) }, describe(items))
        // A merchant whose name starts with a label's word is still a row.
        for row in ["BUDGET RENT A CAR", "Balance App", "REWARDS NETWORK DINING"] { XCTAssertFalse(ScreenshotParser.isSummaryLine("\(row) $64.10"), row) }
        for label in ["Points 3,641 pts", "Payment Due Date Dec 15", "Kontostand 2.341,55 EUR"] { XCTAssertTrue(ScreenshotParser.isSummaryLine(label), label) }
        XCTAssertEqual(at(items, "11.99")?.renewalDate, day(2026, 11, 21), describe(items))
    }

    /// Two rows under three labelled figures: the figures carry no mark, the rows a minus, and the minus is still money out.
    func testFewRowsUnderLabelledFiguresKeepTheirMinusAsMoneyOut() {
        let items = parse(StatementShot(inks: labelled("Spent this month", "£640.00", y: 160) + labelled("Left to spend", "£160.00", y: 220)
            + labelled("Balance", "£2,310.55", y: 280) + [StatementInk("22 Nov", y: 400, size: 26, muted: true)]
            + row("Netflix", "-£10.99", y: 460) + row("Tesco", "-£5.99", y: 540)), "GBP", label: "E rule few rows")
        XCTAssertEqual(amounts(items), Set(["10.99", "5.99"].compactMap { Decimal(string: $0) }), describe(items))
    }

    func testADayWithItsTotalBesideItIsTheGroupsDate() {
        let items = parse(StatementShot(inks: [StatementInk("Yesterday", y: 200, size: 26, muted: true),
                                               StatementInk("-£10.99", y: 200, size: 26, right: true, muted: true)]
            + row("Netflix", "-£10.99", y: 260)
            + [StatementInk("21 November", y: 360, size: 26, muted: true), StatementInk("-£19.99", y: 360, size: 26, right: true, muted: true)]
            + row("Deliveroo", "-£19.99", y: 420)), "GBP", label: "E rule day totals")
        XCTAssertEqual(items.count, 2, describe(items))
        XCTAssertEqual(at(items, "10.99")?.renewalDate, day(2026, 11, 22), describe(items))
        XCTAssertEqual(at(items, "19.99")?.renewalDate, day(2026, 11, 21), describe(items))
        XCTAssertFalse(items.contains { $0.name.lowercased().contains("yesterday") || $0.name.lowercased().contains("november") }, describe(items))
    }

    func testAnInitialInARowsCircleIsNotPartOfTheName() {
        let items = parse(StatementShot(inks: [StatementInk("22 Nov", y: 200, size: 26, muted: true)]
            + row("Spotify", "-£11.99", y: 260, initial: "S") + row("Deliveroo", "-£23.40", y: 340, initial: "D")
            + row("Pret A Manger", "-£6.49", y: 420, initial: "PM")), "GBP", label: "E rule initials")
        XCTAssertEqual(Set(items.map(\.name)), ["Spotify", "Deliveroo", "Pret A Manger"], describe(items))
        // A code in front of a name is not its initial.
        XCTAssertFalse(ScreenshotParser.withoutLogoMarks([ScreenshotParser.TextObservation(text: "DD", boundingBox: CGRect(x: 0.04, y: 0.5, width: 0.04, height: 0.02)),
                                                         ScreenshotParser.TextObservation(text: "Direct Line", boundingBox: CGRect(x: 0.12, y: 0.5, width: 0.3, height: 0.02))])
            .allSatisfy { $0.text != "DD" })
    }

    func testAWordTheScreenCutOffIsNotPartOfTheName() {
        let items = parse(StatementShot(inks: [StatementInk("Nov 20, 2026", y: 200, size: 26, muted: true)]
            + row("ROGERS WIRELESS  AUTOP\u{2026}", "$95.12", y: 260) + row("HYDRO OTTAWA  BILL PA...", "$140.30", y: 340)), "CAD",
            label: "E rule cut off")
        XCTAssertEqual(at(items, "95.12")?.name, "Rogers Wireless", describe(items))
        XCTAssertFalse(at(items, "140.30")?.name.contains(".") ?? true, describe(items))
        XCTAssertFalse(at(items, "140.30")?.name.lowercased().contains("pa") ?? true, describe(items))
    }

    /// The bank's kind of payment under a row: a direct debit repeats, a card payment does not; the day beside it is the row's.
    func testABanksKindOfPaymentUnderARowGivesItsDayAndWhetherItRepeats() {
        let items = parse(StatementShot(inks: [StatementInk("Gebucht", y: 200, size: 24, muted: true)]
            + row("Vodafone GmbH", "-29,99 EUR", y: 260, under: "Lastschrift · 18.11.")
            + row("EDEKA Center", "-61,30 EUR", y: 390, under: "Kartenzahlung · 19.11.")), "EUR", label: "E rule kind")
        let vodafone = at(items, "29.99"), edeka = at(items, "61.30")
        XCTAssertEqual(vodafone?.renewalDate, day(2026, 11, 18), describe(items))
        XCTAssertNil(vodafone?.doubt, "a direct debit repeats: \(describe(items))")
        XCTAssertEqual(edeka?.renewalDate, day(2026, 11, 19), describe(items))
        XCTAssertFalse(edeka.map { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) } ?? false, describe(items))
        let gym = parse(StatementShot(inks: [StatementInk("22 Nov", y: 200, size: 26, muted: true)]
            + row("PureGym Ltd", "-£24.99", y: 260, under: "Direct Debit")), "GBP", label: "E rule direct debit").first
        XCTAssertNil(gym?.doubt, gym.map { describe([$0]) } ?? "nothing")
    }

    /// A card's page of unmarked charges with one amount under a minus and no word for it: money back, not a charge.
    func testAMinusAmongUnmarkedChargesIsMoneyBack() {
        let items = parse(StatementShot(inks: [StatementInk("Nov 21", y: 200, size: 26, muted: true)]
            + row("HULU", "$17.99", y: 260) + row("NETFLIX.COM", "$15.49", y: 340) + row("WHOLE FOODS MKT", "$64.20", y: 420)
            + row("TARGET 00012", "-$25.00", y: 500)), "USD", label: "E rule minus back")
        XCTAssertEqual(amounts(items), Set(["17.99", "15.49", "64.20"].compactMap { Decimal(string: $0) }), describe(items))
        // Where the minus is on every row and the balance unmarked under it, the minus is money out.
        let ledger = parse(StatementShot(inks: [StatementInk("Nov 21", y: 200, size: 26, muted: true)]
            + row("HULU", "-$17.99", y: 260, under: "$1,482.01") + row("NETFLIX.COM", "-$15.49", y: 390, under: "$1,466.52")
            + row("WHOLE FOODS MKT", "-$64.20", y: 520, under: "$1,402.32")), "USD", label: "E rule minus ledger")
        XCTAssertEqual(amounts(ledger), Set(["17.99", "15.49", "64.20"].compactMap { Decimal(string: $0) }), describe(ledger))
    }

    func testVisionsSmallLForACapitalIIsReadBothWays() {
        let openAI = ScreenshotParser.resolveService("OpenAl", catalog: .builtin)
        XCTAssertTrue(openAI.isKnown, openAI.name)
        XCTAssertTrue(openAI.name.contains("OpenAI") || openAI.name.contains("ChatGPT"), openAI.name)
        XCTAssertEqual(ScreenshotParser.resolveService("Hulu", catalog: .builtin).name, "Hulu")
        XCTAssertNil(ScreenshotParser.otherIOrL("Netflix"))
    }

    // MARK: - G9 Rows start where the list starts

    private func amountsOf(_ values: [String]) -> Set<Decimal> { Set(values.compactMap { Decimal(string: $0) }) }

    private let threeCardRows = [StatementInk("SPOTIFY USA", y: 760, size: 30, bold: true), StatementInk("$11.99", y: 760, size: 30, right: true),
                                 StatementInk("Nov 21", y: 806, size: 26, muted: true),
                                 StatementInk("CHEVRON 0091", y: 890, size: 30, bold: true), StatementInk("$38.50", y: 890, size: 30, right: true),
                                 StatementInk("Nov 20", y: 936, size: 26, muted: true),
                                 StatementInk("DROPBOX*PLUS", y: 1020, size: 30, bold: true), StatementInk("$9.99", y: 1020, size: 30, right: true),
                                 StatementInk("Nov 19", y: 1066, size: 26, muted: true)]

    /// Figures under labels no list names, above the list's heading: none is a row, and the day under one gives no date.
    func testFiguresAboveTheListsHeadingAreNeverRowsWhateverTheirWords() {
        let items = parse(StatementShot(inks: labelled("Credit line", "$5,000.00", y: 160) + labelled("Last payment", "$300.00", y: 260)
            + [StatementInk("Nov 15", y: 306, size: 26, muted: true)] + labelled("Cash advance limit", "$1,000.00", y: 400)
            + labelled("Pending charges", "$45.10", y: 480) + [StatementInk("Recent Activity", y: 640, size: 34, bold: true)]
            + threeCardRows), "USD", label: "G9 card")
        XCTAssertEqual(amounts(items), amountsOf(["11.99", "38.50", "9.99"]), describe(items))
        XCTAssertFalse(items.contains { $0.renewalDate == day(2026, 11, 15) }, describe(items))
        XCTAssertEqual(at(items, "11.99")?.renewalDate, day(2026, 11, 21), describe(items))
    }

    /// Under the account's furniture (a labelled figure), a day heading the rows is where the list starts: nothing above it
    /// is a row, an unlabelled figure beside the furniture included (G10).
    func testUnderTheAccountsFurnitureTheFirstDayStartsTheList() {
        let items = parse(StatementShot(inks: labelled("Spent this month", "£640.00", y: 160) + labelled("Cashback earned", "£4.20", y: 230)
            + [StatementInk("Yesterday", y: 360, size: 26, muted: true)]
            + row("Deliveroo", "-£23.40", y: 420) + row("Netflix", "-£10.99", y: 500)), "GBP", label: "G9 day")
        XCTAssertEqual(amounts(items), amountsOf(["23.40", "10.99"]), describe(items))
        XCTAssertEqual(at(items, "10.99")?.renewalDate, day(2026, 11, 22), describe(items))
    }

    func testAListTitledTransactionsDirectlyOverItsRowsKeepsEveryRow() {
        let items = parse(StatementShot(inks: [StatementInk("Transactions", y: 640, size: 40, bold: true)] + threeCardRows), "USD",
                          label: "G9 titled")
        XCTAssertEqual(amounts(items), amountsOf(["11.99", "38.50", "9.99"]), describe(items))
    }

    /// A crop of rows with each row's day under it: no heading and no day heading, so every row stays.
    func testACropWithNoHeadingKeepsEveryRow() {
        let items = parse(StatementShot(inks: threeCardRows), "USD", label: "G9 crop")
        XCTAssertEqual(amounts(items), amountsOf(["11.99", "38.50", "9.99"]), describe(items))
        XCTAssertEqual(at(items, "38.50")?.renewalDate, day(2026, 11, 20), describe(items))
    }

    // MARK: - The sixth batch's rules

    /// A town with the card's cash back beside it, then a weekday alone, under each row: both the row's own. A weekday is
    /// the last such day before today (Monday 23 Nov: Friday is 20 Nov, Wednesday 18 Nov).
    func testATownWithItsCashBackAndAWeekdayUnderARowAreTheRowsOwn() {
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true)]
            + row("Netflix", "$15.49", y: 220) + [StatementInk("Los Gatos, CA", y: 266, size: 26, muted: true),
                StatementInk("1%", y: 268, size: 22, right: true, muted: true), StatementInk("Friday", y: 304, size: 26, muted: true)]
            + row("Starbucks", "$6.45", y: 400) + [StatementInk("Seattle, WA", y: 446, size: 26, muted: true),
                StatementInk("3%", y: 448, size: 22, right: true, muted: true), StatementInk("Wednesday", y: 484, size: 26, muted: true)]),
            "USD", label: "F rule weekday")
        XCTAssertEqual(amounts(items), amountsOf(["15.49", "6.45"]), describe(items))
        XCTAssertEqual(at(items, "15.49")?.renewalDate, day(2026, 11, 20), describe(items))
        XCTAssertEqual(at(items, "6.45")?.renewalDate, day(2026, 11, 18), describe(items))
    }

    /// Under "Scheduled", days are renewals still to come: a count of days is from today, a day read without its year is the
    /// next one, how often sits beside the day, and nothing was seen. Under "Paid" below it, a charge again.
    func testUnderAnUpcomingHeadingDaysAreRenewalsStillToCome() {
        let items = parse(StatementShot(inks: [StatementInk("Scheduled", y: 160, size: 30, bold: true)]
            + row("Disney+", "$13.99", y: 230, under: "in 1 week · Monthly") + row("Adobe", "$59.99", y: 350, under: "Feb 2 · Yearly")
            + [StatementInk("Paid", y: 490, size: 30, bold: true)] + row("Dropbox", "$11.99", y: 560, under: "Nov 9 · Monthly")),
            "USD", label: "F rule upcoming")
        let disney = at(items, "13.99"), adobe = at(items, "59.99"), dropbox = at(items, "11.99")
        XCTAssertEqual(disney?.renewalDate, day(2026, 11, 30), describe(items))
        XCTAssertEqual(disney?.seenOn, [], describe(items))
        XCTAssertEqual(disney?.periodAssumed, false, describe(items))
        XCTAssertEqual(adobe?.renewalDate, day(2027, 2, 2), describe(items))
        XCTAssertEqual(adobe?.frequency, .yearly, describe(items))
        XCTAssertEqual(dropbox?.renewalDate, day(2026, 11, 9), describe(items))
        XCTAssertEqual(dropbox?.seenOn, [day(2026, 11, 9)], describe(items))
    }

    /// The lines under a row that is not taken (money in) are its own: its day never heads the next row.
    func testTheLinesUnderARowNotTakenAreItsOwn() {
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true)]
            + row("Alex Kim", "+$60.00", y: 220, under: "Nov 21 · Money received") + row("Uber", "-$18.32", y: 340, under: "Nov 19 · Payment")
            + row("Hulu", "-$17.99", y: 460, under: "Nov 17 · Automatic Payment")), "USD", label: "F rule skipped")
        XCTAssertEqual(amounts(items), amountsOf(["18.32", "17.99"]), describe(items))
        XCTAssertEqual(at(items, "18.32")?.renewalDate, day(2026, 11, 19), describe(items))
    }

    /// A payment's code alone under a row is its kind: a direct debit repeats, a card's payment does not; neither is a name.
    func testAPaymentCodeAloneUnderARowIsItsKind() {
        let items = parse(StatementShot(inks: [StatementInk("Fri 20 Nov", y: 200, size: 26, muted: true)]
            + row("HARBOUR HOSTING LTD", "-£30.00", y: 260, under: "DD") + row("COSTA COFFEE", "-£3.85", y: 380, under: "VIS")), "GBP",
            label: "F rule codes")
        XCTAssertNotNil(at(items, "30.00"), describe(items))
        XCTAssertNil(at(items, "30.00")?.doubt, "the direct debit repeats: \(describe(items))")
        XCTAssertEqual(at(items, "3.85")?.doubt, .mayNotRepeat, describe(items))
        XCTAssertEqual(items.count, 2, describe(items))
        // A gym's fee and dues repeat.
        for descriptor in ["CRUNCH FITNESS CLUB FEE", "YMCA MONTHLY DUES"] { XCTAssertNil(oneRow(descriptor)?.doubt, descriptor) }
    }

    /// A card statement's sections in the singular: the money-in section ends where "PURCHASE AND ADJUSTMENTS" begins.
    func testASingularSectionHeadingEndsTheMoneyInSection() {
        func line(_ day: String, _ words: String, _ amount: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(day, x: 56, y: y, size: 24), StatementInk(words, x: 260, y: y, size: 24), StatementInk(amount, y: y, size: 24, right: true)]
        }
        let items = parse(StatementShot(dark: false, inks: [StatementInk("OTHER CREDITS", y: 200, size: 22, bold: true)]
            + line("11/02", "RETURN TARGET 00012", "-25.00", y: 250) + [StatementInk("PURCHASE AND ADJUSTMENTS", y: 320, size: 22, bold: true)]
            + line("11/04", "HULU 877-8244858 CA", "17.99", y: 370) + line("11/06", "CHIPOTLE 2231 DENVER CO", "12.40", y: 420)
            + line("11/08", "AUDIBLE ADBL.CO/PYMT", "14.95", y: 470)), "USD", label: "F rule sections")
        XCTAssertEqual(amounts(items), amountsOf(["17.99", "12.40", "14.95"]), describe(items))
        XCTAssertEqual(at(items, "17.99")?.renewalDate, day(2026, 11, 4), describe(items))
    }

    // MARK: - G10 A scrolled list keeps its top rows; G11 a heading with a link beside it

    private func scrolled(_ top: [StatementInk]) -> StatementShot {
        StatementShot(inks: [StatementInk("Joint Account", y: 120, size: 40, bold: true)] + top
            + row("HBO MAX", "-$16.99", y: 360) + row("SHELL 5521", "-$38.10", y: 440)
            + [StatementInk("Nov 19, 2026", y: 560, size: 26, muted: true)]
            + row("AUDIBLE", "-$14.95", y: 620) + row("CHIPOTLE 2231", "-$12.40", y: 700))
    }

    /// No furniture above the first day: the rows above it are a day scrolled off the screen, kept with no date.
    func testAScrolledListKeepsItsTopRowsWithNoDate() {
        let items = parse(scrolled([]), "USD", label: "G10 scrolled")
        XCTAssertEqual(amounts(items), amountsOf(["16.99", "38.10", "14.95", "12.40"]), describe(items))
        XCTAssertNil(at(items, "16.99")?.renewalDate, describe(items))
        XCTAssertNil(at(items, "38.10")?.renewalDate, describe(items))
        XCTAssertEqual(at(items, "14.95")?.renewalDate, day(2026, 11, 19), describe(items))
    }

    /// The account's figure over a state heading: the figure is dropped, the rows under the heading stay, undated.
    func testFurnitureOverAStateHeadingLeavesTheRowsUnderIt() {
        let items = parse(scrolled(labelled("Available", "$1,204.18", y: 200) + [StatementInk("Pending", y: 290, size: 26, muted: true)]),
                          "USD", label: "G10 pending")
        XCTAssertEqual(amounts(items), amountsOf(["16.99", "38.10", "14.95", "12.40"]), describe(items))
        XCTAssertNil(at(items, "16.99")?.renewalDate, describe(items))
    }

    /// The account's figure with no heading under it: the first day starts the list, and the priced lines between the
    /// figure and that day are dropped with it (G10's first rule; a bank's money-in and money-out tiles sit there).
    func testFurnitureOverTheFirstDayDropsWhatIsBetween() {
        let items = parse(scrolled(labelled("Available", "$1,204.18", y: 200)), "USD", label: "G10 furniture")
        XCTAssertEqual(amounts(items), amountsOf(["14.95", "12.40"]), describe(items))
    }

    /// A list heading with a link at its right starts the list; the figure above it, a row without it, is never a row.
    func testAListHeadingWithALinkBesideItStartsTheList() {
        for (heading, link) in [("Recent activity", "Show all"), ("Transactions", "Filter"), ("Umsätze", "Suchen")] {
            let items = parse(StatementShot(inks: labelled("Cash advance limit", "$1,000.00", y: 160)
                + [StatementInk(heading, y: 640, size: 34, bold: true), StatementInk(link, y: 644, size: 28, right: true)]
                + threeCardRows), "USD", label: "G11 \(heading)")
            XCTAssertEqual(amounts(items), amountsOf(["11.99", "38.50", "9.99"]), "\(heading): \(describe(items))")
        }
        // A heading's words with a long run beside it are not a heading with a link.
        let line = ScreenshotParser.clusterLines([
            ScreenshotParser.TextObservation(text: "Transactions", boundingBox: CGRect(x: 0.05, y: 0.8, width: 0.2, height: 0.02)),
            ScreenshotParser.TextObservation(text: "to review before 30 Nov", boundingBox: CGRect(x: 0.5, y: 0.8, width: 0.4, height: 0.02))])
        XCTAssertNil(line.first.flatMap { ScreenshotParser.listHeading($0) })
    }

    // MARK: - The seventh batch's rule

    /// The town a page's rows print between a name and a region, after two different names, comes off even when one word is
    /// left; one shop's two rows ("PURE GYM GB" twice) say nothing about a town.
    func testThePagesOwnTownIsNeverAWordOfAName() {
        let items = parse(StatementShot(inks: [StatementInk("22 Nov", y: 200, size: 26, muted: true)]
            + row("STAN MELBOURNE AU", "-$12.00", y: 260) + row("ALDI STORES Melbourne VIC", "-$38.40", y: 340)
            + row("BUNNINGS Melbourne VIC", "-$19.95", y: 420)), "AUD", label: "V rule towns")
        XCTAssertEqual(at(items, "12.00")?.name.lowercased(), "stan", describe(items))
        XCTAssertFalse(items.contains { $0.name.lowercased().contains("melbourne") }, describe(items))
        XCTAssertEqual(ScreenshotParser.pageTowns(["PURE GYM GB", "PURE GYM GB"]), [])
        XCTAssertEqual(ScreenshotParser.pageTowns(["STAN MELBOURNE AU", "ALDI STORES Melbourne VIC"]), ["melbourne"])
    }

    // MARK: - N1 to N3 a descriptor made a name; G11b a right-to-left heading with its link

    private func cleaned(_ raw: String) -> String? { ScreenshotParser.cleanCandidateServiceName(raw)?.name }

    func testALoneSAfterAWordIsItsPossessive() {
        XCTAssertEqual(cleaned("BOB S DISCOUNT FURNITURE"), "Bob's Discount Furniture")
        XCTAssertEqual(cleaned("DENNY S 0042"), "Denny's")
        XCTAssertEqual(cleaned("MCALISTER S DELI"), "McAlister's Deli")
        XCTAssertEqual(cleaned("M S SIMPLY FOOD"), "M S Simply Food")
        XCTAssertEqual(cleaned("S TOWER CAFE"), "S Tower Cafe")
    }

    func testAWordWithNoVowelKeepsItsCapitals() {
        XCTAssertEqual(cleaned("TFL TRAVEL CHARGE"), "TFL Travel Charge")
        XCTAssertEqual(cleaned("CVS PHARMACY 08412"), "CVS Pharmacy")
        XCTAssertEqual(cleaned("BMW FINANCIAL"), "BMW Financial")
        XCTAssertEqual(cleaned("KFC LEEDS"), "KFC Leeds")
        XCTAssertEqual(cleaned("SKY DIGITAL"), "Sky Digital")
        XCTAssertEqual(cleaned("THE GYM GROUP"), "The Gym Group")
        XCTAssertEqual(cleaned("SAFEWAY MKT"), "Safeway Mkt", "a bank's abbreviation is not an acronym")
    }

    func testACompanysLegalFormAtTheEndComesOff() {
        XCTAssertEqual(cleaned("BOUYGUES TELECOM SA"), "Bouygues Telecom")
        XCTAssertEqual(cleaned("ZALANDO SE"), "Zalando")
        XCTAssertEqual(cleaned("ACME HOSTING PTY LTD"), "Acme Hosting")
        XCTAssertEqual(cleaned("Allianz Versicherungs AG"), "Allianz Versicherungs")
        XCTAssertEqual(cleaned("Müller GmbH & Co. KG"), "Müller")
        XCTAssertEqual(cleaned("SAS"), "SAS", "the last word left stays")
    }

    func testARightToLeftHeadingWithItsLinkStartsTheList() {
        let items = parse(StatementShot(inks: labelled("Cash advance limit", "$1,000.00", y: 160)
            + [StatementInk("عرض الكل", x: 56, y: 644, size: 28), StatementInk("العمليات", y: 640, size: 34, right: true, bold: true)]
            + threeCardRows), "USD", label: "G11b")
        XCTAssertEqual(amounts(items), amountsOf(["11.99", "38.50", "9.99"]), describe(items))
        // A left-to-right heading drawn at the right is not one: the list has no start. (Until R16 this was seen through the
        // account's labelled limit read as a row; with no evidence of a charge on it, that figure is no row either way now.)
        let latinShot = StatementShot(inks: labelled("Cash advance limit", "$1,000.00", y: 160)
            + [StatementInk("Show all", x: 56, y: 644, size: 28), StatementInk("Recent activity", y: 640, size: 34, right: true, bold: true)]
            + threeCardRows)
        let latin = parse(latinShot, "USD", label: "G11b latin")
        XCTAssertNil(ScreenshotParser.pageRows(ScreenshotParser.clusterLines(latinShot.observations), now: day(2026, 11, 23),
                                               calendar: calendar).listTop, describe(latin))
        XCTAssertFalse(amounts(latin).contains(Decimal(string: "1000.00")!), "a limit is no charge: \(describe(latin))")
    }

    // MARK: - The graphical batch's rules

    private func mark(_ text: String, beside name: String) -> Bool {
        let observations = [ScreenshotParser.TextObservation(text: text, boundingBox: CGRect(x: 0.05, y: 0.5, width: 0.05, height: 0.02)),
                            ScreenshotParser.TextObservation(text: name, boundingBox: CGRect(x: 0.17, y: 0.5, width: 0.4, height: 0.02))]
        return !ScreenshotParser.withoutLogoMarks(observations).contains { $0.text == text }
    }

    /// A logo's mark at a row's far left is never a word of the name: its initials (camel case and a "+" included), or a
    /// glyph read as a character or two; a bank's code and a word stay.
    func testALogosMarkBesideARowsNameIsNotItsName() {
        XCTAssertTrue(mark("HF", beside: "HelloFresh"))
        XCTAssertTrue(mark("D+", beside: "Disney+"))
        XCTAssertTrue(mark("Ok", beside: "TESCO EXPRESS"), "a glyph read as letters")
        XCTAssertTrue(mark("口目", beside: "Boots"), "a glyph read in another script")
        XCTAssertTrue(mark("白", beside: "Boots"))
        XCTAssertFalse(mark("SO", beside: "Thames Water"), "the bank's code for a standing order")
        XCTAssertFalse(mark("All", beside: "Money in"), "a filter's word")
    }

    /// The balance is judged by its own figure: a row's amount centred against its name and subline spreads the line, not
    /// the figure, and the row stays.
    func testARowsAmountCentredAgainstItsSublineIsNotTheBalance() {
        let items = parse(StatementShot(inks: [StatementInk("$2,904.11", x: 380, y: 140, size: 64, bold: true),
                                               StatementInk("Activity", y: 280, size: 34, bold: true)]
            + [StatementInk("Hulu", y: 360, size: 32, bold: true), StatementInk("Nov 21", y: 406, size: 26, muted: true),
               StatementInk("-$17.99", y: 380, size: 32, right: true)]
            + [StatementInk("Chipotle", y: 480, size: 32, bold: true), StatementInk("Nov 20", y: 526, size: 26, muted: true),
               StatementInk("-$12.40", y: 500, size: 32, right: true)]), "USD", label: "W rule centred")
        XCTAssertEqual(amounts(items), amountsOf(["17.99", "12.40"]), describe(items))
        XCTAssertEqual(at(items, "17.99")?.renewalDate, day(2026, 11, 21), describe(items))
    }

    /// A middle dot read as "・" or "•" is the separator it stands for.
    func testAMiddleDotReadAnotherWayIsStillTheSeparator() {
        XCTAssertEqual(ScreenshotParser.withMiddleDots("Lastschrift・18.11."), "Lastschrift·18.11.")
        XCTAssertEqual(ScreenshotParser.withMiddleDots("Kartenzahlung • 19.11."), "Kartenzahlung · 19.11.")
        XCTAssertEqual(ScreenshotParser.withMiddleDots("•••• 4821"), "•••• 4821", "a card's hidden digits")
        let items = parse(StatementShot(inks: [StatementInk("Gebucht", y: 200, size: 24, muted: true)]
            + row("Café Rosa", "-8,40 €", y: 260, under: "Kartenzahlung • 19.11.")
            + row("Stadtbibliothek Bonn", "-12,00 €", y: 390, under: "Lastschrift・18.11.")), "EUR", label: "W rule dots")
        XCTAssertEqual(at(items, "8.40")?.renewalDate, day(2026, 11, 19), describe(items))
        XCTAssertEqual(at(items, "12.00")?.renewalDate, day(2026, 11, 18), describe(items))
        XCTAssertNil(at(items, "12.00")?.doubt, "a direct debit repeats: \(describe(items))")
    }

    // MARK: - T1 A description that wraps is one description

    /// A three-row table whose middle description wraps onto a second line: three rows with whole names; the wrapped line
    /// is never a row of its own and never gives its words to the row below.
    func testATableDescriptionThatWrapsIsOneDescription() {
        func cells(_ day: String, _ words: String, _ amount: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(day, x: 40, y: y, size: 24), StatementInk(words, x: 220, y: y, size: 24), StatementInk(amount, x: 40, y: y, size: 24, right: true)]
        }
        let items = parse(StatementShot(dark: false, inks: [
            StatementInk("Date", x: 40, y: 300, size: 22, bold: true), StatementInk("Description", x: 220, y: 300, size: 22, bold: true),
            StatementInk("Amount", x: 40, y: 300, size: 22, right: true, bold: true),
        ] + cells("11/18/2026", "HULU 877-8244858 CA", "17.99", y: 360) + cells("11/19/2026", "CHECKCARD 1119", "41.20", y: 420)
          + [StatementInk("COSTCO WHSE #0482 OAKVILLE", x: 220, y: 454, size: 24)]
          + cells("11/20/2026", "SPOTIFY USA", "11.99", y: 516)), "USD", label: "T1 wrapped")
        XCTAssertEqual(amounts(items), amountsOf(["17.99", "41.20", "11.99"]), describe(items))
        let costco = at(items, "41.20")
        XCTAssertTrue(costco?.name.lowercased().contains("costco") == true, describe(items))
        XCTAssertFalse(costco?.name.lowercased().contains("checkcard") ?? true, describe(items))
        XCTAssertEqual(costco?.renewalDate, day(2026, 11, 19), describe(items))
        XCTAssertEqual(at(items, "11.99")?.name, "Spotify", "the row below keeps its own words: \(describe(items))")
    }

    // MARK: - The second graphical batch's rules

    /// A running balance tight under a row's signed amount, beside the row's subline: the subline gives the row its day, the
    /// balance is never a charge; under a row not taken too. An unsigned row a row's height further down is a row.
    func testARunningBalanceUnderASignedAmountIsNotACharge() {
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true)]
            + [StatementInk("Spotify", y: 220, size: 30, bold: true), StatementInk("-$11.99", y: 220, size: 30, right: true),
               StatementInk("Nov 21 · Recurring", y: 262, size: 24, muted: true), StatementInk("$1,203.44", y: 262, size: 22, right: true, muted: true)]
            + [StatementInk("Refund from Etsy", y: 340, size: 30, bold: true), StatementInk("+$25.00", y: 340, size: 30, right: true),
               StatementInk("Nov 20 · Refund", y: 382, size: 24, muted: true), StatementInk("$1,215.43", y: 382, size: 22, right: true, muted: true)]
            + [StatementInk("POS KIOSK 0042", y: 480, size: 30, bold: true), StatementInk("$4.10", y: 480, size: 30, right: true)]),
            "USD", label: "X rule balance")
        XCTAssertEqual(amounts(items), amountsOf(["11.99", "4.10"]), describe(items))
        XCTAssertEqual(at(items, "11.99")?.renewalDate, day(2026, 11, 21), describe(items))
    }

    /// A day line at the list's edge, left of the rows' names, as near the row above as the row below: it heads the rows
    /// under it, and the row above keeps its own group's day.
    func testADayAtTheListsEdgeHeadsTheRowsUnderIt() {
        func logoRow(_ name: String, _ amount: String, _ under: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(name, x: 150, y: y, size: 30), StatementInk(amount, y: y, size: 30, right: true),
             StatementInk(under, x: 150, y: y + 40, size: 24, muted: true)]
        }
        let items = parse(StatementShot(inks: [StatementInk("Thursday 19 November", y: 200, size: 26, muted: true)]
            + logoRow("Audible", "-£7.99", "Card payment", y: 250)
            + [StatementInk("Tuesday 17 November", y: 340, size: 26, muted: true)]
            + logoRow("Deliveroo", "-£23.40", "Card payment", y: 384)), "GBP", label: "X rule edge")
        XCTAssertEqual(at(items, "7.99")?.renewalDate, day(2026, 11, 19), describe(items))
        XCTAssertEqual(at(items, "23.40")?.renewalDate, day(2026, 11, 17), describe(items))
    }

    /// An amount centred against a name and its subline, read with the subline: the name's amount; money in is left out.
    func testAnAmountCentredUnderANameIsTheNamesAmount() {
        let items = parse(StatementShot(inks: [StatementInk("Movimientos", y: 140, size: 34, bold: true),
                                               StatementInk("Hoy", y: 220, size: 24, muted: true)]
            + [StatementInk("Filmin", x: 150, y: 270, size: 30), StatementInk("Recibo domiciliado", x: 150, y: 310, size: 24, muted: true),
               StatementInk("-8,99 €", y: 298, size: 30, right: true)]
            + [StatementInk("ACME SL", x: 150, y: 380, size: 30), StatementInk("Nómina", x: 150, y: 420, size: 24, muted: true),
               StatementInk("+1.950,00 €", y: 408, size: 30, right: true)]), "EUR", label: "X rule centred")
        XCTAssertEqual(amounts(items), amountsOf(["8.99"]), describe(items))
        XCTAssertEqual(at(items, "8.99")?.name, "Filmin", describe(items))
        XCTAssertEqual(at(items, "8.99")?.renewalDate, day(2026, 11, 23), describe(items))
    }

    /// The same mark, no money's, on every amount (the yen read as "·"): the reader's money.
    func testOneMisreadMarkOnEveryAmountIsTheReadersMoney() {
        let items = parse(StatementShot(inks: [StatementInk("ご利用明細", y: 140, size: 34, bold: true),
                                               StatementInk("11月21日(土)", y: 220, size: 24, muted: true)]
            + row("HULU JAPAN", "·1,026", y: 280) + row("U-NEXT", "·2,189", y: 360) + row("DAZN", "·4,200", y: 440)), "JPY", label: "X rule yen")
        XCTAssertEqual(amounts(items), amountsOf(["1026", "2189", "4200"]), describe(items))
        XCTAssertTrue(items.allSatisfy { $0.currency == "JPY" }, describe(items))
        XCTAssertFalse(ScreenshotParser.marksMisread(["#552", "#4417", "#0482"], reader: "JPY"), "a store's number is no money")
    }

    /// Right to left, a logo's mark sits at the far right beside the name; a code after an amount on a left-to-right line stays.
    func testRightToLeftALogosMarkAtTheFarRightIsNotTheName() {
        func box(_ minX: CGFloat, _ maxX: CGFloat) -> CGRect { CGRect(x: minX, y: 0.5, width: maxX - minX, height: 0.02) }
        let arabic = ScreenshotParser.withoutLogoMarks([
            ScreenshotParser.TextObservation(text: "ر.س 35.00-", boundingBox: box(0.04, 0.26)),
            ScreenshotParser.TextObservation(text: "Shahid", boundingBox: box(0.68, 0.82)),
            ScreenshotParser.TextObservation(text: "S", boundingBox: box(0.88, 0.91))])
        XCTAssertFalse(arabic.contains { $0.text == "S" }, "\(arabic.map(\.text))")
        let latin = ScreenshotParser.withoutLogoMarks([
            ScreenshotParser.TextObservation(text: "REFUND AMAZON", boundingBox: box(0.05, 0.4)),
            ScreenshotParser.TextObservation(text: "25.00", boundingBox: box(0.7, 0.84)),
            ScreenshotParser.TextObservation(text: "CR", boundingBox: box(0.87, 0.92))])
        XCTAssertTrue(latin.contains { $0.text == "CR" }, "a credit's mark stays: \(latin.map(\.text))")
    }

    // MARK: - R1 A bank feed's rows anchored on its amounts; S1 days in an impossible order

    /// What hangs under an amount: the row's day (its own, before any header's), points, a percentage, a balance; none is a
    /// price, and a figure in a row's words is never its price either.
    func testWhatHangsUnderAnAmountIsTheRowsNeverAPrice() {
        func feedRow(_ name: String, _ under: String, _ amount: String, _ below: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(name, x: 130, y: y, size: 30, bold: true), StatementInk(under, x: 130, y: y + 40, size: 24, muted: true),
             StatementInk(amount, y: y, size: 30, right: true), StatementInk(below, y: y + 40, size: 22, right: true, muted: true)]
        }
        let items = parse(StatementShot(inks: [StatementInk("Activity", y: 140, size: 34, bold: true),
                                               StatementInk("Yesterday", y: 220, size: 24, muted: true)]
            + feedRow("Max", "Subscription", "-$16.99", "Nov 19", y: 270)
            + feedRow("Lyft", "Ride · save $2.00 next time", "-$23.10", "+23 pts", y: 380)
            + feedRow("Calm", "Subscription", "-$69.99", "5%", y: 490)), "USD", label: "R1 hanging")
        XCTAssertEqual(amounts(items), amountsOf(["16.99", "23.10", "69.99"]), describe(items))
        XCTAssertEqual(at(items, "16.99")?.renewalDate, day(2026, 11, 19), "its own day under the amount: \(describe(items))")
        XCTAssertEqual(at(items, "23.10")?.renewalDate, day(2026, 11, 22), "the header's day: \(describe(items))")
    }

    /// An amount centred against a name and its subline, a glyph at the logo's place: the name is the top line's, and the
    /// glyph is no part of it; a row not taken keeps its dated subline, which never dates the row under it.
    func testARowsBandHoldsItsNameItsSublinesAndNothingOfItsNeighbours() {
        let items = parse(StatementShot(inks: [StatementInk("Transactions", y: 140, size: 34, bold: true)]
            + [StatementInk("Disney Plus", x: 130, y: 220, size: 30), StatementInk("口", x: 50, y: 236, size: 30),
               StatementInk("Card payment", x: 130, y: 258, size: 24, muted: true), StatementInk("-$13.99", y: 246, size: 30, right: true)]
            + [StatementInk("Sam Lee", x: 130, y: 340, size: 30), StatementInk("+$40.00", y: 340, size: 30, right: true),
               StatementInk("Nov 18 · Money received", x: 130, y: 380, size: 24, muted: true)]
            + [StatementInk("Etsy", x: 130, y: 460, size: 30), StatementInk("-$27.30", y: 460, size: 30, right: true),
               StatementInk("Nov 16 · Payment", x: 130, y: 500, size: 24, muted: true)]), "USD", label: "R1 band")
        XCTAssertEqual(amounts(items), amountsOf(["13.99", "27.30"]), describe(items))
        XCTAssertEqual(at(items, "13.99")?.name, "Disney+", describe(items))
        XCTAssertEqual(at(items, "27.30")?.renewalDate, day(2026, 11, 16), describe(items))
    }

    /// S1: X2's first reading, its day headers as near the row above as the row below and at the names' edge, so each was read
    /// with the row above: the days come out rising and falling, and every day from a day's line is dropped. No wrong day.
    func testDaysInAnImpossibleOrderFromDayLinesAreDropped() {
        func row(_ name: String, _ amount: String, _ under: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(name, y: y, size: 30), StatementInk(amount, y: y, size: 30, right: true),
             StatementInk(under, y: y + 42, size: 24, muted: true)]
        }
        let items = parse(StatementShot(inks: [StatementInk("Monday 23 November", y: 200, size: 26, muted: true)]
            + row("Netflix.com", "-£10.99", "Card payment", y: 250) + row("Tesco Stores", "-£23.40", "Contactless", y: 360)
            + [StatementInk("Friday 20 November", y: 455, size: 26, muted: true)]
            + row("Sky Digital", "-£46.00", "Direct Debit", y: 515) + row("Boots", "-£7.99", "Card payment", y: 625)
            + [StatementInk("Wednesday 18 November", y: 720, size: 26, muted: true)]
            + row("Pret A Manger", "-£6.49", "Card payment", y: 780)), "GBP", label: "S1 order")
        let truth: [(String, Date)] = [("10.99", day(2026, 11, 23)), ("23.40", day(2026, 11, 23)), ("46.00", day(2026, 11, 20)),
                                       ("7.99", day(2026, 11, 20)), ("6.49", day(2026, 11, 18))]
        for item in items {
            guard let date = item.renewalDate else { continue }
            XCTAssertEqual(date, truth.first { Decimal(string: $0.0) == item.amount }?.1, "no wrong day: \(describe(items))")
        }
        XCTAssertTrue(ScreenshotParser.isImpossibleOrder([day(2026, 11, 23), day(2026, 11, 20), day(2026, 11, 23)]))
        XCTAssertFalse(ScreenshotParser.isImpossibleOrder([day(2026, 11, 23), day(2026, 11, 23), day(2026, 11, 20)]))
    }

    /// The third graphical batch's two rules: a state heading under the account's figures side by side starts the list
    /// (the figures are no row), and a day beside a pill under a row's name is the row's day, never a row of its own.
    func testAStateUnderTheFiguresStartsTheListAndADayBesideAPillIsTheRows() {
        let items = parse(StatementShot(inks: [StatementInk("Available", y: 140, size: 24, muted: true), StatementInk("Balance", x: 330, y: 140, size: 24, muted: true),
                                               StatementInk("$980.12", y: 172, size: 34, bold: true), StatementInk("$1,010.40", x: 330, y: 172, size: 34, bold: true),
                                               StatementInk("Pending", y: 260, size: 28, bold: true)]
            + [StatementInk("MAX", x: 130, y: 320, size: 30, bold: true), StatementInk("-$16.99", y: 320, size: 30, right: true)]
            + [StatementInk("Sun 22 Nov", y: 420, size: 24, muted: true)]
            + [StatementInk("LYFT RIDE", x: 130, y: 480, size: 30, bold: true), StatementInk("-$23.10", y: 480, size: 30, right: true),
               StatementInk("Transport", x: 130, y: 520, size: 22, muted: true), StatementInk("Nov 21", x: 260, y: 520, size: 22, muted: true)]
            + [StatementInk("CALM.COM", x: 130, y: 600, size: 30, bold: true), StatementInk("-$69.99", y: 600, size: 30, right: true)]),
            "USD", label: "R1 state and pill")
        XCTAssertEqual(amounts(items), amountsOf(["16.99", "23.10", "69.99"]), describe(items))
        XCTAssertNil(at(items, "16.99")?.renewalDate, "a pending row before any day: \(describe(items))")
        XCTAssertEqual(at(items, "23.10")?.renewalDate, day(2026, 11, 21), describe(items))
        XCTAssertFalse(items.contains { $0.name.lowercased().contains("transport") }, describe(items))
    }

    // MARK: - The fourth graphical batch's rules

    /// A descriptor in capitals that wraps between its name's line and its amount is one name; a phone number's line is not.
    func testADescriptorThatWrapsInAFeedRowIsOneName() {
        func row(_ first: String, _ second: String, _ amount: String, _ day: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(first, x: 130, y: y, size: 26, bold: true), StatementInk(second, x: 130, y: y + 30, size: 26, bold: true),
             StatementInk(amount, y: y + 16, size: 28, right: true), StatementInk(day, x: 130, y: y + 64, size: 22, muted: true)]
        }
        let items = parse(StatementShot(inks: [StatementInk("Posted", y: 140, size: 26, bold: true)]
            + row("CHECKCARD 1118 WHOLE", "FOODS MKT 10234 AUSTIN TX", "-$64.12", "Nov 21", y: 200)
            + row("HULU 877-8244858", "CA", "-$17.99", "Nov 20", y: 320)
            + row("PELOTON MEMBERSHIP", "866-679-9129 NY", "-$44.00", "Nov 19", y: 440)), "USD", label: "Z rule wraps")
        XCTAssertTrue(at(items, "64.12")?.name.lowercased().contains("whole foods") == true, describe(items))
        XCTAssertEqual(at(items, "17.99")?.name, "Hulu", describe(items))
        XCTAssertFalse(items.contains { $0.name.range(of: #"\d{3}-\d{3}"#, options: .regularExpression) != nil }, describe(items))
        XCTAssertEqual(at(items, "44.00")?.renewalDate, day(2026, 11, 19), describe(items))
    }

    /// A subscription list: the list's count with its total is no row, an ended section's rows are ended, the tab bar is no
    /// item, and a logo's letter is no part of a name.
    func testASubscriptionListsTotalEndedRowsAndTabBar() {
        func row(_ logo: String, _ name: String, _ under: String, _ amount: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(logo, x: 50, y: y + 14, size: 28, bold: true), StatementInk(name, x: 130, y: y, size: 30, bold: true),
             StatementInk(under, x: 130, y: y + 40, size: 24, muted: true), StatementInk(amount, y: y + 14, size: 30, right: true)]
        }
        let items = parse(StatementShot(inks: [StatementInk("Subscriptions", y: 120, size: 44, bold: true),
                                               StatementInk("2 active · £24.98 a month", y: 186, size: 26, muted: true)]
            + row("H", "Hulu", "Next payment 30 Nov", "£12.99", y: 260) + row("C", "Crunchyroll", "Next payment 8 Dec", "£11.99", y: 380)
            + [StatementInk("Ended", y: 500, size: 26, bold: true)] + row("P", "Paramount Plus", "Ended 1 Nov", "£6.99", y: 560)
            + [StatementInk("Home", x: 60, y: 2110, size: 22, muted: true), StatementInk("Payments", x: 330, y: 2110, size: 22, muted: true),
               StatementInk("Subscriptions", x: 600, y: 2110, size: 22, muted: true), StatementInk("Help", x: 900, y: 2110, size: 22, muted: true)]),
            "GBP", label: "Z rule list")
        XCTAssertNil(at(items, "24.98"), describe(items))
        XCTAssertEqual(at(items, "12.99")?.name, "Hulu", describe(items))
        XCTAssertEqual(at(items, "12.99")?.renewalDate, day(2026, 11, 30), describe(items))
        XCTAssertTrue(at(items, "6.99")?.isCancelled ?? true, describe(items))
        XCTAssertFalse(items.contains { $0.name.lowercased().contains("payments") || $0.name.lowercased().contains("home") }, describe(items))
    }
}
