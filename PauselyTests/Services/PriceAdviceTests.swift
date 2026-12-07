import XCTest
@testable import Pausely

/// What the add forms offer for a service's price: which country's prices a person sees, the three
/// kinds of suggestion (read for their country, approximate, nothing), and the 12-month rule. Built on a
/// small book of its own, so each case says exactly what it holds.
final class PriceAdviceTests: XCTestCase {

    private let rates = CurrencyRates(perUSD: ["KRW": 1400, "CAD": Decimal(string: "1.4")!, "EUR": Decimal(string: "0.9")!,
                                               "GBP": Decimal(string: "0.75")!, "INR": 90])
    private let today = PriceAdviceTests.day(2026, 12, 6)

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func market(_ country: String, _ currency: String, _ plans: [(String, String, PriceBook.Period)],
                        standard: String? = nil, checked: String = "2026-12-06") -> PriceBook.Market {
        PriceBook.Market(country: country, currency: currency, source: "https://www.example.com/\(country.lowercased())/plans",
                         checked: checked, standard: standard,
                         plans: plans.map { PriceBook.Plan(name: $0.0, price: Decimal(string: $0.1)!, period: $0.2) })
    }

    /// Netflix-like: three plans and no usual one; Notion-like: Canada charged in US dollars.
    private var book: PriceBook {
        PriceBook(services: [
            PriceBook.Service(id: "streamer", names: ["Streamer", "Streamer Plus"], markets: [
                market("US", "USD", [("Basic", "8.99", .month), ("Standard", "19.99", .month), ("Premium", "26.99", .month)]),
                market("KR", "KRW", [("Basic", "7000", .month), ("Standard", "13500", .month), ("Premium", "17000", .month)]),
                market("DE", "EUR", [("Basic", "6.99", .month), ("Standard", "15.99", .month)]),
                market("FR", "EUR", [("Basic", "7.99", .month), ("Standard", "14.99", .month)]),
            ]),
            PriceBook.Service(id: "notes", names: ["Notes"], markets: [
                market("US", "USD", [("Plus", "12", .month)]),
                market("CA", "USD", [("Plus", "12", .month)]),
            ]),
            PriceBook.Service(id: "music", names: ["Music"], markets: [
                market("US", "USD", [("Individual", "11.99", .month)]),
                market("GB", "GBP", [("Individual", "11.99", .month), ("Individual (annual)", "119", .year)], standard: "Individual"),
            ]),
            PriceBook.Service(id: "calm", names: ["Calm"], markets: [
                market("CA", "CAD", [("Premium (annual)", "89.99", .year)]),
            ]),
            PriceBook.Service(id: "old", names: ["Old"], markets: [
                market("US", "USD", [("Only", "5", .month)], checked: "2025-11-01"),
                market("CA", "CAD", [("Only", "7", .month)], checked: "2026-12-06"),
            ]),
        ])
    }

    private func advice(_ name: String, _ currency: String, region: String?, now: Date? = nil) -> PriceSuggestion? {
        PriceAdvice.suggestion(forServiceNamed: name, currency: currency, region: region, book: book, rates: rates, now: now ?? today)
    }

    // MARK: - Which market

    func testTheRegionIsUsedWhenItIsChargedInTheChosenCurrency() throws {
        let notes = try XCTUnwrap(book.service(named: "notes"))
        XCTAssertEqual(PriceAdvice.market(for: notes, currency: "USD", region: "CA", now: today)?.market.country, "CA",
                       "Canada is charged in US dollars, and the person chose US dollars")
        XCTAssertNil(PriceAdvice.market(for: notes, currency: "CAD", region: "CA", now: today),
                     "no Canadian-dollar price was read")
        let suggestion = try XCTUnwrap(advice("Notes", "CAD", region: "CA"))
        XCTAssertEqual(suggestion.kind, .about)
        XCTAssertEqual(suggestion.market.country, "US", "worked out from the US price")
    }

    func testOtherwiseItIsTheCountryThatUsesTheCurrency() throws {
        let streamer = try XCTUnwrap(book.service(named: "Streamer"))
        let korean = try XCTUnwrap(PriceAdvice.market(for: streamer, currency: "krw", region: "US", now: today))
        XCTAssertEqual(korean.market.country, "KR")
        XCTAssertFalse(korean.approximate)
        XCTAssertEqual(PriceAdvice.market(for: streamer, currency: "USD", region: "EC", now: today)?.market.country, "US")
        XCTAssertNil(PriceAdvice.market(for: streamer, currency: "INR", region: "IN", now: today))
    }

    func testTheEuroIsTheRegionsOwnInGermanyFranceAndSpainAndGermanysElsewhere() throws {
        let streamer = try XCTUnwrap(book.service(named: "Streamer"))
        let germany = try XCTUnwrap(PriceAdvice.market(for: streamer, currency: "EUR", region: "DE", now: today))
        XCTAssertEqual(germany.market.country, "DE")
        XCTAssertFalse(germany.approximate)
        let france = try XCTUnwrap(PriceAdvice.market(for: streamer, currency: "EUR", region: "FR", now: today))
        XCTAssertEqual(france.market.country, "FR")
        XCTAssertFalse(france.approximate)

        // Italy, and Spain where this service has no Spanish price, get Germany's, as an approximate one.
        for region in ["IT", "ES", "US", nil] as [String?] {
            let elsewhere = try XCTUnwrap(PriceAdvice.market(for: streamer, currency: "EUR", region: region, now: today))
            XCTAssertEqual(elsewhere.market.country, "DE", region ?? "no region")
            XCTAssertTrue(elsewhere.approximate, region ?? "no region")
        }
        let italy = try XCTUnwrap(advice("Streamer", "EUR", region: "IT"))
        XCTAssertEqual(italy.kind, .about)
        XCTAssertNil(italy.prefill)
        XCTAssertEqual(italy.choices.map(\.amount), [Decimal(string: "6.99"), Decimal(string: "15.99")], "Germany's own figures")
        XCTAssertTrue(italy.choices.allSatisfy(\.isApproximate))
        XCTAssertTrue(PriceAdvice.sourceLine(for: italy).hasPrefix(PriceAdvice.basedOn("DE")), "it says it is the price in Germany")
    }

    // MARK: - The three kinds

    func testOnePlanReadForTheCountryIsFilledIn() throws {
        let music = try XCTUnwrap(advice("Music", "USD", region: "US"))
        XCTAssertEqual(music.kind, .exact)
        XCTAssertEqual(music.prefill?.amount, Decimal(string: "11.99"))
        XCTAssertFalse(music.offersChoices, "one plan is filled in, not offered as a row")
        XCTAssertEqual(PriceAdvice.typical(music, frequency: .monthly, currency: "USD"), Decimal(string: "11.99"))
        XCTAssertNil(PriceAdvice.typical(music, frequency: .monthly, currency: "CAD"), "not in another currency")
    }

    func testSeveralPlansAreOfferedAndNoneFilledInUnlessThePageMarkedOne() throws {
        let streamer = try XCTUnwrap(advice("streamer plus", "KRW", region: "KR"))
        XCTAssertEqual(streamer.kind, .exact)
        XCTAssertTrue(streamer.offersChoices)
        XCTAssertNil(streamer.prefill, "the page marked no plan as the usual one")
        XCTAssertEqual(streamer.choices.map(\.plan), ["Basic", "Standard", "Premium"])
        XCTAssertEqual(streamer.choices.map(\.amount), [7000, 13500, 17000])
        XCTAssertTrue(streamer.choices.allSatisfy { $0.currency == "KRW" && !$0.isApproximate })
        XCTAssertNil(PriceAdvice.typical(streamer, frequency: .monthly, currency: "KRW"))

        let music = try XCTUnwrap(advice("Music", "GBP", region: "GB"))
        XCTAssertTrue(music.offersChoices)
        XCTAssertEqual(music.prefill?.plan, "Individual", "the plan the page marked")
        XCTAssertEqual(music.prefill?.amount, Decimal(string: "11.99"))
    }

    /// A reader of the market's language sees the plans under the market's own names; anyone else under
    /// the names as the research wrote them. The usual plan is filled in whatever it is called, and two
    /// plans sold under one name are told apart by how often each is charged.
    func testPlansAreNamedForTheReader() throws {
        let book = PriceBook(services: [PriceBook.Service(id: "streamer", names: ["Streamer"], markets: [
            PriceBook.Market(country: "KR", currency: "KRW", source: "https://www.example.com/kr/plans", checked: "2026-12-06",
                             standard: "스탠다드 (Standard)", plans: [
                                PriceBook.Plan(name: "광고형 스탠다드 (Standard with ads)", price: 7000, period: .month, local: "광고형 스탠다드"),
                                PriceBook.Plan(name: "스탠다드 (Standard)", price: 13500, period: .month, local: "스탠다드"),
                                PriceBook.Plan(name: "Personal", price: 125000, period: .year),
                                PriceBook.Plan(name: "Personal", price: 12500, period: .month)]),
        ])])
        func advice(_ currency: String, region: String, _ language: String) throws -> PriceSuggestion {
            try XCTUnwrap(PriceAdvice.suggestion(forServiceNamed: "Streamer", currency: currency, region: region, book: book,
                                                 rates: rates, now: today, language: language))
        }
        let yearly = BillingFrequency.yearly.displayName, monthly = BillingFrequency.monthly.displayName

        let korean = try advice("KRW", region: "KR", "ko")
        XCTAssertEqual(korean.choices.map(\.plan), ["광고형 스탠다드", "스탠다드", "Personal (\(yearly))", "Personal (\(monthly))"])
        XCTAssertEqual(korean.prefill?.plan, "스탠다드", "the usual plan is filled in under the reader's name for it")
        XCTAssertEqual(korean.prefill?.amount, 13500)
        XCTAssertEqual(Set(korean.choices.map(\.id)).count, 4)

        let english = try advice("KRW", region: "US", "en")
        XCTAssertEqual(english.choices.map(\.plan),
                       ["광고형 스탠다드 (Standard with ads)", "스탠다드 (Standard)", "Personal (\(yearly))", "Personal (\(monthly))"])
        XCTAssertEqual(english.prefill?.plan, "스탠다드 (Standard)")
        XCTAssertEqual(english.choices.map(\.amount), korean.choices.map(\.amount), "the same plans and prices, named for the reader")

        // Worked out from the Korean price for someone paying in dollars: still named for the reader.
        let about = try advice("USD", region: "US", "ko")
        XCTAssertEqual(about.kind, .about)
        XCTAssertEqual(about.choices.first?.plan, "광고형 스탠다드")
        XCTAssertEqual(try advice("USD", region: "US", "ja").choices.first?.plan, "광고형 스탠다드 (Standard with ads)")
    }

    func testWithNoPriceInTheCurrencyAnApproximateOneIsWorkedOutFromTheUSPrice() throws {
        let streamer = try XCTUnwrap(advice("Streamer", "INR", region: "IN"))
        XCTAssertEqual(streamer.kind, .about)
        XCTAssertEqual(streamer.market.country, "US", "the US price is preferred")
        XCTAssertNil(streamer.prefill, "an approximate price is never filled in")
        // 8.99 × 90 = 809.1 → 809; 19.99 × 90 = 1,799.1 → 1,800; 26.99 × 90 = 2,429.1 → 2,430
        XCTAssertEqual(streamer.choices.map(\.amount), [809, 1800, 2430])
        XCTAssertTrue(streamer.choices.allSatisfy { $0.isApproximate && $0.currency == "INR" })
        XCTAssertNil(PriceAdvice.typical(streamer, frequency: .monthly, currency: "INR"))

        let won = try XCTUnwrap(advice("Notes", "KRW", region: "KR"))
        XCTAssertEqual(won.choices.first?.amount, 16800, "12 × 1,400")
        let text = PriceAdvice.priceText(try XCTUnwrap(won.choices.first))
        XCTAssertTrue(text.hasPrefix("About"), text)
        XCTAssertTrue(text.contains(MoneyFormat.string(16800, "KRW")), text)
        XCTAssertEqual(MoneyFormat.string(16800, "KRW", locale: Locale(identifier: "en_US")), "₩16,800", "written as won are, with no decimals")
        XCTAssertTrue(PriceAdvice.sourceLine(for: won).hasPrefix(PriceAdvice.basedOn("US")))

        // Only a Canadian price: worked out from that.
        let calm = try XCTUnwrap(advice("Calm", "USD", region: "US"))
        XCTAssertEqual(calm.kind, .about)
        XCTAssertEqual(calm.market.country, "CA")
        XCTAssertEqual(calm.choices.first?.amount, Decimal(string: "64.3"), "89.99 ÷ 1.4 = 64.278…")
    }

    func testNothingIsSuggestedForAServiceOrCurrencyItCannotStandBehind() {
        XCTAssertNil(advice("Netflix Premium", "USD", region: "US"), "a plan's name is not the service's")
        XCTAssertNil(advice("Unknown Service", "USD", region: "US"))
        XCTAssertNil(advice("Streamer", "XYZ", region: "US"), "no rate to work an approximate price out with")
    }

    // MARK: - Age

    func testAPriceReadMoreThanTwelveMonthsAgoIsNotOffered() throws {
        let read = try XCTUnwrap(book.service(named: "Streamer")?.markets.first)
        XCTAssertTrue(PriceAdvice.isFresh(read, now: Self.day(2027, 12, 6)), "twelve months to the day")
        XCTAssertFalse(PriceAdvice.isFresh(read, now: Self.day(2027, 12, 7)))
        XCTAssertEqual(advice("Streamer", "KRW", region: "KR", now: Self.day(2027, 12, 6))?.kind, .exact)
        XCTAssertNil(advice("Streamer", "KRW", region: "KR", now: Self.day(2027, 12, 7)), "every price is too old")

        // The US price was read in 2025: in US dollars only the newer Canadian one is left, worked out.
        let old = try XCTUnwrap(advice("Old", "USD", region: "US"))
        XCTAssertEqual(old.kind, .about)
        XCTAssertEqual(old.market.country, "CA")
        XCTAssertEqual(try XCTUnwrap(advice("Old", "USD", region: "US", now: Self.day(2026, 10, 31))).kind, .exact,
                       "before its twelve months were up it was offered")
    }

    // MARK: - Tapping a plan

    func testTappingAYearlyPlanMakesTheFormYearly() throws {
        let music = try XCTUnwrap(advice("Music", "GBP", region: "GB"))
        let yearly = try XCTUnwrap(music.choices.first { $0.frequency == .yearly })
        let filled = PriceAdvice.filling(with: yearly, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(filled.frequency, .yearly)
        XCTAssertEqual(filled.amountText, "119.00")
        XCTAssertEqual(PriceAdvice.chosen(in: music, typed: 119, typedNothing: false, frequency: .yearly), yearly)
        XCTAssertNil(PriceAdvice.chosen(in: music, typed: 119, typedNothing: false, frequency: .monthly))
        XCTAssertEqual(PriceAdvice.chosen(in: music, typed: nil, typedNothing: true, frequency: .monthly)?.plan, "Individual",
                       "while nothing is typed, the filled-in plan is the one ticked")

        let streamer = try XCTUnwrap(advice("Streamer", "KRW", region: "KR"))
        let standard = try XCTUnwrap(streamer.choices.first { $0.plan == "Standard" })
        let won = PriceAdvice.filling(with: standard, locale: Locale(identifier: "ko_KR"))
        XCTAssertEqual(won.amountText, "13500", "no decimals and no grouping in the field")
        XCTAssertEqual(won.frequency, .monthly)
        XCTAssertEqual(AmountText.parse(won.amountText, currency: "KRW", locale: Locale(identifier: "ko_KR")), 13500)
    }

    /// A single yearly plan is filled in with the form made yearly: the price is only filled in when the
    /// billing cycle is the plan's, and the first-run slip keeps it as a yearly line.
    func testASingleYearlyPlanIsFilledInAsYearly() throws {
        let calm = try XCTUnwrap(advice("Calm", "CAD", region: "CA"))
        XCTAssertEqual(calm.prefill?.frequency, .yearly)
        XCTAssertNil(PriceAdvice.typical(calm, frequency: .monthly, currency: "CAD"))
        XCTAssertEqual(PriceAdvice.typical(calm, frequency: .yearly, currency: "CAD"), Decimal(string: "89.99"))
    }

    // MARK: - Money

    func testAnApproximatePriceKeepsThreeFiguresAndTheCurrencysDecimals() {
        XCTAssertEqual(AmountText.roughly(Decimal(string: "26464.8")!, currency: "KRW"), 26500)
        XCTAssertEqual(AmountText.roughly(Decimal(string: "12.586")!, currency: "CAD"), Decimal(string: "12.6"))
        XCTAssertEqual(AmountText.roughly(Decimal(string: "3135.8")!, currency: "JPY"), 3140)
        XCTAssertEqual(AmountText.roughly(Decimal(string: "4.186")!, currency: "USD"), Decimal(string: "4.19"))
        XCTAssertEqual(AmountText.roughly(Decimal(string: "361619.3")!, currency: "IDR"), 362000)
    }

    /// Korean won: in the currency list, written with no decimals, and 13500 typed is 13,500 won.
    func testWonIsOfferedWrittenWithoutDecimalsAndReadAsTyped() {
        XCTAssertTrue(CurrencyManager.shared.currencies.contains { $0.code == "KRW" })
        XCTAssertEqual(MoneyFormat.fractionDigits(for: "KRW"), 0)
        XCTAssertEqual(MoneyFormat.string(13500, "KRW", locale: Locale(identifier: "en_US")), "₩13,500")
        XCTAssertEqual(MoneyFormat.string(13500, "KRW", locale: Locale(identifier: "ko_KR")), "₩13,500")
        for typed in ["13500", "13,500", "13.500", "１３５００"] {
            XCTAssertEqual(AmountText.parse(typed, currency: "KRW", locale: Locale(identifier: "en_US")), 13500, typed)
        }
        XCTAssertEqual(AmountText.text(for: 13500, currency: "KRW", locale: Locale(identifier: "en_US")), "13500")
    }
}
