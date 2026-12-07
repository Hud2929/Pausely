import XCTest
import UIKit
@testable import Pausely

/// The anonymous spending benchmark: the server's answer, where a person's month falls among it, what
/// Insights says about it, and the once-a-day question (`SpendBenchmark`, `SpendBenchmarkService`).
@MainActor
final class SpendBenchmarkTests: XCTestCase {

    private var savedLanguage: String?

    override func setUp() {
        super.setUp()
        savedLanguage = UserDefaults.standard.string(forKey: L10n.languageKey)
        UserDefaults.standard.set("en", forKey: L10n.languageKey)
    }

    override func tearDown() {
        UserDefaults.standard.set(savedLanguage, forKey: L10n.languageKey)
        super.tearDown()
    }

    private let answer = #"{"cuts": [18, 29, 41, 53, 66, 81, 99, 124, 168], "as_of": "2026-12-06", "people": 120}"#
    private let sample = SpendBenchmark(people: 120, cuts: [18, 29, 41, 53, 66, 81, 99, 124, 168], asOf: "2026-12-06")
    private let tenToNinety: [Decimal] = [10, 20, 30, 40, 50, 60, 70, 80, 90]
    private let noon = Date(timeIntervalSince1970: 1_796_558_400)   // 2026-12-06 12:00 UTC
    private let day: TimeInterval = 24 * 60 * 60

    private func freshDefaults() throws -> UserDefaults {
        let name = "SpendBenchmarkTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func dollars(_ amount: Decimal, _ frequency: BillingFrequency = .monthly,
                         status: SubscriptionStatus = .active, currency: String = "USD") -> Subscription {
        Subscription(name: "Plan", amount: amount, currency: currency, billingFrequency: frequency, status: status)
    }

    // MARK: - The server's answer

    func testTheServersAnswerIsReadWhole() throws {
        let read = try XCTUnwrap(SpendBenchmark.decode(Data(answer.utf8)))
        XCTAssertEqual(read, sample)
        XCTAssertEqual(read.typicalMonthly, 66, "the 50th percentile")
        let shown = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour], from: try XCTUnwrap(read.day))
        XCTAssertEqual([shown.year, shown.month, shown.day, shown.hour], [2026, 12, 6, 12], "noon on that day, where the person is")
    }

    func testNothingToShowAndAnswersOfAnotherShapeShowNothing() {
        let cuts = "[18, 29, 41, 53, 66, 81, 99, 124, 168]"
        let bodies = [
            #"{"people": 0}"#,
            "", "null", "[]", "not json",
            #"{"people": 40, "cuts": \#(cuts), "as_of": "2026-12-06"}"#,              // fewer than 50
            #"{"people": 55, "cuts": \#(cuts), "as_of": "2026-12-06"}"#,              // not counted in tens
            #"{"people": 60, "cuts": [1, 2, 3, 4, 5, 6, 7, 8], "as_of": "2026-12-06"}"#,       // eight points
            #"{"people": 60, "cuts": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10], "as_of": "2026-12-06"}"#, // ten points
            #"{"people": 60, "cuts": [9, 8, 7, 6, 5, 4, 3, 2, 1], "as_of": "2026-12-06"}"#,    // highest first
            #"{"people": 60, "cuts": [-1, 2, 3, 4, 5, 6, 7, 8, 9], "as_of": "2026-12-06"}"#,   // below zero
            #"{"people": 60, "cuts": \#(cuts), "as_of": "2026-02-30"}"#,              // no such day
            #"{"people": 60, "cuts": \#(cuts), "as_of": "6 Dec"}"#,
            #"{"people": 60, "cuts": \#(cuts)}"#,
        ]
        for body in bodies {
            XCTAssertNil(SpendBenchmark.decode(Data(body.utf8)), body)
        }
    }

    // MARK: - Where the person stands

    func testEveryTenthAndBothEnds() {
        let cases: [(Decimal, SpendStanding)] = [
            (Decimal(string: "0.5")!, .lessThan(9)), (Decimal(string: "9.99")!, .lessThan(9)),   // under the lowest point
            (10, .lessThan(8)), (15, .lessThan(8)),
            (20, .lessThan(7)), (25, .lessThan(7)),
            (30, .lessThan(6)), (35, .lessThan(6)),
            (40, .middle), (45, .middle),
            (50, .middle), (55, .middle),
            (60, .moreThan(6)), (65, .moreThan(6)),
            (70, .moreThan(7)), (75, .moreThan(7)),
            (80, .moreThan(8)), (85, .moreThan(8)),
            (90, .moreThan(9)), (100_000, .moreThan(9)),                                        // at the highest and far past it
        ]
        for (monthly, expected) in cases {
            XCTAssertEqual(SpendStanding.of(monthly, among: tenToNinety), expected, "\(monthly) a month")
        }
    }

    func testEachStandingIsSaidPlainly() {
        XCTAssertEqual(SpendStanding.lessThan(7).sentence, "You spend less each month than about 7 in 10 people using Pausely.")
        XCTAssertEqual(SpendStanding.moreThan(8).sentence, "You spend more each month than about 8 in 10 people using Pausely.")
        XCTAssertEqual(SpendStanding.middle.sentence, "Your monthly spending is about in the middle for people using Pausely.")
        let all = (6...9).flatMap { [SpendStanding.lessThan($0).sentence, SpendStanding.moreThan($0).sentence] } + [SpendStanding.middle.sentence]
        for tenths in 6...9 {
            XCTAssertTrue(SpendStanding.lessThan(tenths).sentence.contains("about \(tenths) in 10 people"))
            XCTAssertTrue(SpendStanding.moreThan(tenths).sentence.contains("about \(tenths) in 10 people"))
        }
        for sentence in all {
            for judgement in ["only", "too ", "great", "good", "bad", "well", "over", "under", "careful", "!"] {
                XCTAssertFalse(sentence.lowercased().contains(judgement), "\"\(sentence)\" judges with \"\(judgement)\"")
            }
        }
    }

    // MARK: - The person's own month

    func testTheMonthIsWhatIsChargingInDollars() {
        let list = [
            dollars(Decimal(string: "8.92")!, currency: "EUR"),        // 10 dollars at the built-in rate
            dollars(120, .yearly),                                      // 10 a month
            dollars(5, status: .trial),                                 // a trial that turns into a charge counts
            dollars(500, status: .cancelled),                           // a cancelled one does not
        ]
        XCTAssertEqual(SpendBenchmark.monthlyTotal(of: list, rates: .fallback), 25)
    }

    func testNothingChargingIsNoComparison() {
        let lists: [[Subscription]] = [[], [dollars(30, status: .cancelled)], [dollars(0)]]
        for list in lists {
            XCTAssertNil(SpendBenchmark.monthlyTotal(of: list, rates: .fallback))
            XCTAssertNil(SpendComparison.make(benchmark: sample, subscriptions: list, currency: "USD", rates: .fallback))
        }
        XCTAssertNil(SpendComparison.make(benchmark: nil, subscriptions: [dollars(30)], currency: "USD", rates: .fallback),
                     "no answer from the server, no section")
    }

    /// The server leaves out an account with a charge in a currency it has no rate for, rather than
    /// guess; the person's own month is held to the same rule. A free one in that currency is no charge.
    func testAChargeThatCannotBeConvertedLeavesTheComparisonOut() {
        XCTAssertNil(SpendBenchmark.monthlyTotal(of: [dollars(20), dollars(10, currency: "XYZ")], rates: .fallback))
        XCTAssertEqual(SpendBenchmark.monthlyTotal(of: [dollars(20), dollars(0, currency: "XYZ")], rates: .fallback), 20)
    }

    func testTheTypicalMonthIsInThePersonsOwnCurrency() throws {
        let list = [dollars(Decimal(string: "147.92")!)]
        let inEuros = try XCTUnwrap(SpendComparison.make(benchmark: sample, subscriptions: list, currency: "EUR", rates: .fallback, now: noon))
        let euros = MoneyFormat.string(Decimal(66) * Decimal(string: "0.892")!, "EUR", locale: L10n.locale, wholeUnits: true)
        XCTAssertTrue(euros.contains("59") && euros.contains("€"), euros)
        XCTAssertEqual(inEuros.typical, "The typical person using Pausely spends about \(euros) a month.")
        XCTAssertEqual(inEuros.standing, .moreThan(8), "147.92 dollars is past the 80th percentile (124) and short of the 90th (168)")

        let inDollars = try XCTUnwrap(SpendComparison.make(benchmark: sample, subscriptions: list, currency: "USD", rates: .fallback, now: noon))
        XCTAssertEqual(inDollars.typical, "The typical person using Pausely spends about \(MoneyFormat.string(66, "USD", locale: L10n.locale, wholeUnits: true)) a month.")
        XCTAssertEqual(inDollars.standing, inEuros.standing, "the display currency does not move the person")

        let noRate = try XCTUnwrap(SpendComparison.make(benchmark: sample, subscriptions: list, currency: "XYZ", rates: .fallback, now: noon))
        XCTAssertNil(noRate.typical, "no figure rather than one in the wrong currency")
    }

    func testTheFootnoteSaysWhereFromHowManyAndWhen() throws {
        let later = noon.addingTimeInterval(day)
        let comparison = try XCTUnwrap(SpendComparison.make(benchmark: sample, subscriptions: [dollars(30)], currency: "USD",
                                                            rates: .fallback, now: later))
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        XCTAssertEqual(comparison.footnote,
                       "Compared on this \(device) with anonymous totals from 120+ people who keep their list in a Pausely account. "
                       + "Worked out \(L10n.day(try XCTUnwrap(sample.day), now: later)).")
    }

    /// Seen on the first capture: at 7:48 pm on Dec 6 in New York the line said "Worked out Dec 7",
    /// the server's UTC date. Worked out before now, a date after today can only mean today.
    func testADayAheadOfTheLocalDateIsShownAsToday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 19, minute: 48)))
        let dated = { (asOf: String) in SpendBenchmark(people: 120, cuts: self.sample.cuts, asOf: asOf).shownDay(now: evening, calendar: calendar) }
        XCTAssertEqual(dated("2026-12-07"), evening, "tomorrow's UTC date: worked out today")
        let today = try XCTUnwrap(dated("2026-12-06"))
        XCTAssertTrue(calendar.isDate(today, inSameDayAs: evening))
        let earlier = try XCTUnwrap(dated("2026-12-04"))
        XCTAssertEqual(calendar.component(.day, from: earlier), 4, "an earlier day is that day")

        let comparison = try XCTUnwrap(SpendComparison.make(benchmark: SpendBenchmark(people: 120, cuts: sample.cuts, asOf: "2026-12-07"),
                                                            subscriptions: [dollars(30)], currency: "USD", rates: .fallback, now: evening))
        XCTAssertTrue(comparison.footnote.hasSuffix("Worked out \(L10n.day(evening, now: evening))."), comparison.footnote)
    }

    // MARK: - The once-a-day question

    func testOneQuestionADayAndTheAnswerIsKeptOnThePhone() async throws {
        let defaults = try freshDefaults()
        var asked = 0
        let service = SpendBenchmarkService(defaults: defaults, canAsk: true) {
            asked += 1
            return .benchmark(self.sample)
        }
        XCTAssertNil(service.benchmark)
        await service.refreshIfDue(now: noon)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(service.benchmark, sample)

        await service.refreshIfDue(now: noon.addingTimeInterval(day - 60))
        XCTAssertEqual(asked, 1, "not again within the day")
        await service.refreshIfDue(now: noon.addingTimeInterval(day))
        XCTAssertEqual(asked, 2, "a day later it asks again")
        await service.refreshIfDue(now: noon.addingTimeInterval(-day))
        XCTAssertEqual(asked, 3, "a clock set back past the last question asks again rather than waiting days")

        let relaunched = SpendBenchmarkService(defaults: defaults, canAsk: true) {
            XCTFail("the kept answer is shown without asking")
            return .offline
        }
        XCTAssertEqual(relaunched.benchmark, sample, "kept on this iPhone")
        await relaunched.refreshIfDue(now: noon.addingTimeInterval(-day + 60))
    }

    func testAMissingFunctionOrNobodyToCompareWithHidesTheCard() async throws {
        XCTAssertEqual(SpendBenchmarkService.reply(status: 404, body: Data(#"{"code": "PGRST202"}"#.utf8)), .nothingToShow)
        XCTAssertEqual(SpendBenchmarkService.reply(status: 200, body: Data(#"{"people": 0}"#.utf8)), .nothingToShow)
        XCTAssertEqual(SpendBenchmarkService.reply(status: 200, body: Data(answer.utf8)), .benchmark(sample))
        XCTAssertEqual(SpendBenchmarkService.reply(status: 500, body: Data()), .serverError)
        XCTAssertEqual(SpendBenchmarkService.reply(status: 401, body: Data()), .serverError)

        let defaults = try freshDefaults()
        var replies: [SpendBenchmarkService.Reply] = [.benchmark(sample), .nothingToShow]
        let service = SpendBenchmarkService(defaults: defaults, canAsk: true) { replies.removeFirst() }
        await service.refreshIfDue(now: noon)
        XCTAssertEqual(service.benchmark, sample)
        await service.refreshIfDue(now: noon.addingTimeInterval(day))
        XCTAssertNil(service.benchmark, "the card goes")
        XCTAssertNil(SpendComparison.make(benchmark: service.benchmark, subscriptions: [dollars(30)], currency: "USD", rates: .fallback))
        XCTAssertNil(SpendBenchmarkService(defaults: defaults, canAsk: false).benchmark, "and the answer is no longer kept")
    }

    func testOfflineShowsNothingNewAndNeverLoops() async throws {
        let defaults = try freshDefaults()
        var asked = 0
        let service = SpendBenchmarkService(defaults: defaults, canAsk: true) {
            asked += 1
            return .offline
        }
        await service.refreshIfDue(now: noon)
        XCTAssertEqual(asked, 1, "one question, not a loop")
        XCTAssertNil(service.benchmark, "nothing to show, and no error either")
        await service.refreshIfDue(now: noon.addingTimeInterval(60))
        XCTAssertEqual(asked, 2, "an unanswered question does not use up the day's: the next look at Insights asks")
    }

    func testAServerErrorUsesTheDaysQuestionAndKeepsWhatWasKept() async throws {
        let defaults = try freshDefaults()
        var replies: [SpendBenchmarkService.Reply] = [.benchmark(sample), .serverError]
        var asked = 0
        let service = SpendBenchmarkService(defaults: defaults, canAsk: true) {
            asked += 1
            return replies.removeFirst()
        }
        await service.refreshIfDue(now: noon)
        await service.refreshIfDue(now: noon.addingTimeInterval(day))
        XCTAssertEqual(service.benchmark, sample, "yesterday's answer, with its date, stays")
        await service.refreshIfDue(now: noon.addingTimeInterval(day + 3_600))
        XCTAssertEqual(asked, 2, "no second question the same day")
    }

    func testAServiceThatMayNotAskNeverDoes() async throws {
        let service = SpendBenchmarkService(defaults: try freshDefaults(), canAsk: false) {
            XCTFail("asked")
            return .offline
        }
        await service.refreshIfDue(now: noon)
        XCTAssertNil(service.benchmark)
        XCTAssertFalse(SpendBenchmarkService.asksTheServer, "a test run never reaches the live project")
    }

    /// Asked as a signed-out visitor would ask: the public key and nothing else. No account token,
    /// no cookie, no cache, and nothing about the person or their list in the request.
    func testTheQuestionCarriesNoAccountAndNothingAboutThePerson() throws {
        let project = try XCTUnwrap(URL(string: "https://example.supabase.co"))
        let request = SpendBenchmarkService.request(project: project, publicKey: "public-key")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://example.supabase.co/rest/v1/rpc/spend_benchmark")
        XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "public-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer public-key", "the public key, never an account's token")
        XCTAssertEqual(request.httpBody, Data("{}".utf8), "nothing about the person or their list")
        XCTAssertEqual(Set(request.allHTTPHeaderFields?.keys.map { $0.lowercased() } ?? []),
                       ["apikey", "authorization", "content-type", "accept"])
        XCTAssertFalse(request.httpShouldHandleCookies)

        let configuration = SpendBenchmarkService.session.configuration
        XCTAssertNil(configuration.urlCache)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
        XCTAssertFalse(configuration.waitsForConnectivity)
    }
}
