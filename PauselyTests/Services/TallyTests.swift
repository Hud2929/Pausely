import XCTest
@testable import Pausely

/// The first-run tally: what lands on the slip, what it adds up to, how the guess compares, and
/// what joins the list after sign-up.
final class TallyTests: XCTestCase {
    private let rates = CurrencyRates(perUSD: ["USD": 1, "CAD": Decimal(string: "1.4")!])
    /// The day the price book was read: its prices are offered for twelve months after it.
    private let read: Date = {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))!
    }()
    private func service(_ name: String) -> TallyService {
        TallyCatalog.services.first { $0.name == name }!
    }
    private func typical(_ name: String, _ currency: String, region: String = "US") -> Decimal? {
        Tally.typicalAmount(service(name), payingIn: currency, region: region, now: read)
    }

    func testTappingAddsAtTheTypicalPriceAndTappingAgainRemoves() {
        var tally = Tally(currency: "USD")
        tally.toggle(service("Spotify"), region: "US", now: read)
        tally.toggle(service("Apple Music"), region: "US", now: read)
        XCTAssertEqual(tally.lines.map(\.name), ["Spotify", "Apple Music"])
        XCTAssertEqual(tally.lines[0].amount, Decimal(string: "12.99"))
        XCTAssertEqual(tally.monthlyTotal(rates: rates), Decimal(string: "24.98"))
        XCTAssertEqual(tally.yearlyTotal(rates: rates), Decimal(string: "299.76"))

        tally.toggle(service("Spotify"), region: "US", now: read)
        XCTAssertEqual(tally.lines.map(\.name), ["Apple Music"])
    }

    func testCanadianPriceIsTheCanadianListPriceNotAnExchangeRate() {
        // $12.99 at the exchange rate would be about 18 Canadian dollars; Spotify charges 13.99 there.
        XCTAssertEqual(typical("Spotify", "CAD", region: "CA"), Decimal(string: "13.99"))
        var tally = Tally(currency: "cad")
        tally.toggle(service("Spotify"), region: "CA", now: read)
        XCTAssertEqual(tally.lines[0].currency, "CAD")
        XCTAssertEqual(tally.monthlyTotal(rates: rates), Decimal(string: "13.99"))
    }

    func testAServiceWithoutAPriceInThisCurrencyIsAskedNotGuessed() {
        // Discord's page states its price in US dollars only.
        XCTAssertNil(typical("Discord Nitro", "CAD", region: "CA"))
        XCTAssertEqual(typical("Discord Nitro", "USD"), Decimal(string: "9.99"))
        // YouTube's page showed only Canadian prices to the reader, so there is none in US dollars.
        XCTAssertNil(typical("YouTube Premium", "USD"))
        // Netflix lists three plans and marks none: the person picks one, nothing is assumed.
        XCTAssertNil(typical("Netflix", "USD"))
        var tally = Tally(currency: "USD")
        tally.toggle(service("YouTube Premium"), region: "US", now: read)
        XCTAssertTrue(tally.lines.isEmpty, "nothing is added at a made-up price")
        tally.toggle(service("YouTube Premium"), amount: Decimal(string: "13.99"), confirmed: true)
        XCTAssertEqual(tally.lines.map(\.amount), [Decimal(string: "13.99")], "it goes on at the price the person types")
        XCTAssertNil(TallyCatalog.price(forServiceNamed: "netflix", payingIn: "JPY", region: "JP", now: read))
        XCTAssertEqual(TallyCatalog.price(forServiceNamed: " apple music ", payingIn: "jpy", region: "JP", now: read), 1180)
    }

    /// A plan picked on the price sheet goes on the slip at its period: a yearly plan is a yearly line.
    func testAPlanPickedYearlyIsAYearlyLine() {
        var tally = Tally(currency: "USD")
        tally.toggle(service("Claude Pro"), amount: 200, frequency: .yearly, confirmed: true)
        XCTAssertEqual(tally.lines.first?.frequency, .yearly)
        XCTAssertEqual(tally.subscriptions().first?.billingFrequency, .yearly)
        XCTAssertEqual(tally.yearlyTotal(rates: rates), 200, "once a year, not twelve times")
    }

    func testACurrencyWithoutLocalPricesGetsNoGuess() {
        XCTAssertNil(typical("Netflix", "INR", region: "IN"))
        var tally = Tally(currency: "INR")
        tally.toggle(service("Netflix"), region: "IN", now: read)
        XCTAssertTrue(tally.lines.isEmpty, "nothing is added until the person types a price")

        tally.toggle(service("Netflix"), amount: 649, confirmed: true)
        XCTAssertEqual(tally.lines.first?.amount, 649)
        XCTAssertFalse(tally.isApproximate)
    }

    func testCorrectingAPriceChangesTheTotalAndStopsItBeingApproximate() {
        var tally = Tally(currency: "USD")
        tally.toggle(service("Spotify"), region: "US", now: read)
        XCTAssertTrue(tally.isApproximate)
        tally.setAmount(Decimal(string: "7.99")!, for: "Spotify")
        XCTAssertEqual(tally.monthlyTotal(rates: rates), Decimal(string: "7.99"))
        XCTAssertFalse(tally.isApproximate)

        tally.setAmount(-5, for: "Spotify")
        XCTAssertEqual(tally.lines[0].amount, Decimal(string: "7.99"), "a negative price is ignored")
    }

    func testVerdictComparesTheGuessWithTheTotal() {
        var tally = Tally(currency: "USD")
        tally.toggle(service("Spotify"), region: "US", now: read)       // 12.99
        tally.toggle(service("Claude Pro"), region: "US", now: read)    // 20 → 32.99

        tally.guess = 20
        XCTAssertEqual(tally.verdict(rates: rates),
                       .more(monthly: Decimal(string: "12.99")!, yearly: Decimal(string: "155.88")!))
        tally.guess = 30
        XCTAssertEqual(tally.verdict(rates: rates), .close)
        tally.guess = 36
        XCTAssertEqual(tally.verdict(rates: rates), .close)
        tally.guess = 60
        XCTAssertEqual(tally.verdict(rates: rates), .less(monthly: Decimal(string: "27.01")!))
    }

    func testUSOnlyServicesAreHiddenElsewhere() {
        XCTAssertTrue(TallyCatalog.services(payingIn: "USD").contains { $0.name == "Hulu" })
        XCTAssertFalse(TallyCatalog.services(payingIn: "CAD").contains { $0.name == "Hulu" })
        XCTAssertTrue(TallyCatalog.services(payingIn: "CAD").contains { $0.name == "Netflix" })
    }

    /// A price is on the grid only from the price book, where each has the page it was read from and
    /// the day (`PriceBookTests`). Prices used to come from press round-ups as well; two of the eight
    /// that could be checked were wrong.
    func testEveryPriceComesFromThePriceBook() {
        XCTAssertEqual(Set(TallyCatalog.services.map(\.name)).count, TallyCatalog.services.count)
        for tile in TallyCatalog.services {
            guard let plan = Tally.typicalPlan(tile, payingIn: "USD", region: "US", now: read) else { continue }
            let market = PriceBook.shipped.service(named: tile.name)?.markets.first { $0.country == "US" && $0.currency == "USD" }
            XCTAssertTrue(market?.plans.contains { $0.name == plan.plan && $0.price == plan.amount } == true, tile.name)
            XCTAssertNotNil(market?.checkedDate, tile.name)
        }
        let playStation = PriceBook.shipped.service(named: "PlayStation Plus")?.markets.first { $0.country == "US" }
        XCTAssertEqual(playStation?.plans.first { $0.name == "Essential" }?.price, Decimal(string: "10.99"), "not the 9.99 a round-up gave")
        XCTAssertEqual(typical("Disney+", "USD"), Decimal(string: "12.49"), "not 11.99")
    }

    func testSubscriptionsAreMonthlyWithNoRenewalDateInvented() {
        var tally = Tally(currency: "USD")
        tally.toggle(service("Audible"), region: "US", now: read)
        let subscription = tally.subscriptions()[0]
        XCTAssertEqual(subscription.name, "Audible")
        XCTAssertEqual(subscription.amount, Decimal(string: "8.99"), "Standard, the plan Audible's page marks")
        XCTAssertEqual(subscription.billingFrequency, .monthly)
        XCTAssertNil(subscription.nextBillingDate)
    }

    func testPendingTallySurvivesSignUpAndClears() {
        let defaults = UserDefaults(suiteName: "TallyTests-\(UUID().uuidString)")!
        var tally = Tally(currency: "USD")
        tally.guess = 40
        tally.toggle(service("Spotify"), region: "US", now: read)
        XCTAssertEqual(tally.lines.count, 1)
        PendingTally.save(tally, defaults: defaults)
        XCTAssertEqual(PendingTally.load(defaults: defaults), tally)
        PendingTally.clear(defaults: defaults)
        XCTAssertNil(PendingTally.load(defaults: defaults))
    }

    /// Someone who ticks nine learnt on Home, after making the account, that the free plan
    /// tracks five. The reveal says it under "Keep my list" when the slip holds more, in the
    /// words of what the importer then does.
    func testTheRevealSaysTheFreeLimitBeforeTheAccountWhenTheSlipHoldsMore() throws {
        var tally = Tally(currency: "USD")
        let priced = TallyCatalog.services.filter { Tally.typicalAmount($0, payingIn: "USD", region: "US", now: read) != nil }
        for service in priced.prefix(FreeTier.subscriptionLimit) { tally.toggle(service, region: "US", now: read) }
        XCTAssertEqual(tally.lines.count, FreeTier.subscriptionLimit)
        XCTAssertFalse(FreeTier.isExceeded(by: tally.subscriptions()), "five fit: nothing to say")
        tally.toggle(priced[FreeTier.subscriptionLimit], region: "US", now: read)
        XCTAssertTrue(FreeTier.isExceeded(by: tally.subscriptions()))

        // The sentence is true of the importer: the most expensive are added, the rest wait.
        let plan = PendingTally.plan(lines: tally.lines, existingNames: [], freeSlots: FreeTier.subscriptionLimit)
        XCTAssertEqual(plan.add.count, FreeTier.subscriptionLimit)
        XCTAssertEqual(plan.wait.count, 1)
        let cheapestAdded = try XCTUnwrap(plan.add.map(\.yearlyCost).min())
        XCTAssertTrue(plan.wait.allSatisfy { $0.yearlyCost <= cheapestAdded })

        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let screen = root.appendingPathComponent("Pausely/Views/FirstRun/RevealStep.swift")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: screen.path), "Sources aren't readable from this test run")
        let source = try String(contentsOf: screen, encoding: .utf8)
        let button = try XCTUnwrap(source.range(of: ".accessibilityIdentifier(\"keepListButton\")"))
        // The free-limit notice sits right below the slip (above the bottom action bar) so the
        // person sees it before keeping their list and can pick which 5 to track, without clipping slip lines.
        let beforeAccount = String(source[..<button.lowerBound])
        XCTAssertTrue(beforeAccount.contains("if FreeTier.isExceeded(by: tally.subscriptions()) {"))
        XCTAssertTrue(beforeAccount.contains("L10n.string(\"The free plan tracks \\(FreeTier.subscriptionLimit), the most expensive first. The rest wait until you make room or go Pro.\")"))
    }

    func testImportPlanFillsFreeSlotsWithTheMostExpensiveAndSkipsWhatIsAlreadyListed() {
        func line(_ name: String, _ amount: String) -> TallyLine {
            TallyLine(name: name, category: "entertainment", amount: Decimal(string: amount)!, currency: "USD")
        }
        let lines = [line("iCloud+", "2.99"), line("Netflix", "17.99"), line("Spotify", "12.99"), line("Audible", "14.95")]

        let free = PendingTally.plan(lines: lines, existingNames: ["netflix"], freeSlots: 2)
        XCTAssertEqual(free.add.map(\.name), ["Audible", "Spotify"])
        XCTAssertEqual(free.wait.map(\.name), ["iCloud+"])

        let pro = PendingTally.plan(lines: lines, existingNames: [], freeSlots: nil)
        XCTAssertEqual(pro.add.count, 4)
        XCTAssertTrue(pro.wait.isEmpty)

        let full = PendingTally.plan(lines: lines, existingNames: [], freeSlots: -1)
        XCTAssertTrue(full.add.isEmpty)
        XCTAssertEqual(full.wait.count, 4)
    }
}
