import XCTest
@testable import Pausely

/// The monthly check-in, from the history and list only: what was paid, against the month before,
/// the decisions, one thing to notice, what is coming, and the running count.
final class MonthlyCheckInTests: XCTestCase {

    /// Toronto: its clocks went back on 1 November 2026, inside the month most of these are about.
    private var cal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }
    private let rates = CurrencyRates(perUSD: ["USD": 1, "CAD": 2])

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func sub(_ name: String, _ amount: Decimal, currency: String = "USD", frequency: BillingFrequency = .monthly,
                     anchor: Date?, status: SubscriptionStatus = .active, trialEnds: Date? = nil) -> Subscription {
        Subscription(name: name, amount: amount, currency: currency, billingFrequency: frequency, nextBillingDate: anchor,
                     notifyBeforeDays: 3, trialEndsAt: trialEnds, status: status)
    }

    private func event(_ kind: LifecycleEvent.Kind, _ sub: Subscription, on date: Date, amount: Decimal? = nil,
                       previous: Decimal? = nil, renewal: Date? = nil) -> LifecycleEvent {
        LifecycleEvent(id: UUID(), kind: kind, subscriptionId: sub.id, subscriptionName: sub.name, date: date,
                       amount: amount ?? sub.amount, currency: sub.currency, frequency: sub.billingFrequency,
                       previousAmount: previous, renewalDate: renewal)
    }

    private func input(_ events: [LifecycleEvent], _ subs: [Subscription], minutes: [UUID: Int] = [:],
                       overlaps: [OverlapDetector.Group] = []) -> MonthlyCheckIn.Input {
        MonthlyCheckIn.Input(events: events, subscriptions: subs, displayCurrency: "USD", rates: rates,
                             minutesLogged: minutes, overlaps: overlaps)
    }

    // MARK: - No charges, no check-in

    func testAMonthWithNoChargesHasNoCheckIn() {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        // Kept and added in November, but nothing charged.
        let events = [event(.added, netflix, on: at(2026, 11, 2)), event(.kept, netflix, on: at(2026, 11, 20), renewal: at(2026, 12, 8))]
        XCTAssertNil(MonthlyCheckIn.report(for: at(2026, 11, 15), input: input(events, [netflix]), now: at(2026, 12, 2), calendar: cal))
    }

    // MARK: - One month only

    func testOneMonthOnlyHasNoComparison() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        let spotify = sub("Spotify", Decimal(string: "10.99")!, anchor: at(2026, 12, 20))
        let events = [event(.renewed, netflix, on: at(2026, 11, 8)), event(.renewed, spotify, on: at(2026, 11, 20)),
                      event(.kept, netflix, on: at(2026, 11, 6, 9), renewal: at(2026, 11, 8))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix, spotify]),
                                                         now: at(2026, 12, 2, 9), calendar: cal))
        XCTAssertEqual(report.month, at(2026, 11, 1, 0))
        XCTAssertEqual(report.charges.map(\.name), ["Netflix", "Spotify"])
        XCTAssertEqual(report.paid, .init(amount: Decimal(string: "26.48")!, currency: "USD", converted: false))
        XCTAssertNil(report.previous)
        XCTAssertNil(report.change)
        XCTAssertEqual(report.kept, 1)
        XCTAssertEqual(report.cancelled, 0)
        XCTAssertEqual(report.undecided, 1, "Spotify went through with no decision; Netflix was kept")
        // What is still to come in December, from the 2nd: both, the larger named.
        XCTAssertEqual(report.coming.map(\.name), ["Netflix", "Spotify"])
        XCTAssertEqual(report.comingTotal.amount, Decimal(string: "26.48")!)
        XCTAssertEqual(report.largestComing?.name, "Netflix")
        XCTAssertEqual(report.firstAwaiting?.name, "Netflix")
        XCTAssertEqual(report.running, .init(since: at(2026, 11, 6, 9), kept: 1, cancelled: 0))
    }

    func testTheMonthBeforeIsComparedWhenItHasCharges() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        let events = [event(.renewed, netflix, on: at(2026, 10, 8), amount: Decimal(string: "12.49")!), event(.renewed, netflix, on: at(2026, 11, 8))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix]), now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(report.previous?.amount, Decimal(string: "12.49")!)
        XCTAssertEqual(report.change, 3)
        XCTAssertEqual(report.previousMonth, at(2026, 10, 1, 0))
    }

    // MARK: - What to notice

    func testAPriceThatRoseIsWhatIsNoticedFirst() throws {
        let netflix = sub("Netflix", Decimal(string: "17.99")!, anchor: at(2026, 12, 8))
        let trial = sub("Disney+", Decimal(string: "7.99")!, anchor: at(2026, 12, 15))
        let events = [event(.renewed, netflix, on: at(2026, 11, 8)),
                      event(.priceChanged, netflix, on: at(2026, 11, 3), previous: Decimal(string: "15.49")!),
                      event(.trialEnded, trial, on: at(2026, 11, 15))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix, trial]),
                                                         now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(report.finding, .priceRose(name: "Netflix", from: Decimal(string: "15.49")!, to: Decimal(string: "17.99")!,
                                                  currency: "USD", on: at(2026, 11, 3)))
        XCTAssertEqual(report.charges.count, 2, "the trial that became paid is a charge")
    }

    func testThenATrialThatBecamePaidThenOverlapsThenNoHoursThenTheLargestAhead() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        let trial = sub("Disney+", Decimal(string: "7.99")!, anchor: at(2026, 12, 15))
        let renewed = event(.renewed, netflix, on: at(2026, 11, 8))
        // A price that went down is not a rise.
        let down = event(.priceChanged, netflix, on: at(2026, 11, 3), previous: Decimal(string: "17.99")!)
        let paid = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1),
                                                       input: input([renewed, down, event(.trialEnded, trial, on: at(2026, 11, 15))], [netflix, trial]),
                                                       now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(paid.finding, .trialBecamePaid(.init(subscriptionId: trial.id, name: "Disney+", amount: Decimal(string: "7.99")!,
                                                            currency: "USD", date: at(2026, 11, 15))))

        let group = OverlapDetector.Group(cluster: .videoStreaming, subscriptions: [netflix, trial],
                                          monthlyTotal: Decimal(string: "23.48")!, annualTotal: Decimal(string: "281.76")!, isConverted: false)
        let overlap = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input([renewed], [netflix, trial], overlaps: [group]),
                                                          now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(overlap.finding, .overlap(kind: "Video streaming", names: ["Netflix", "Disney+"],
                                                 monthly: .init(amount: Decimal(string: "23.48")!, currency: "USD", converted: false)))

        let idle = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input([renewed], [netflix, trial], minutes: [netflix.id: 0, trial.id: 120]),
                                                       now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(idle.finding, .noHoursLogged(name: "Netflix", amount: Decimal(string: "15.49")!, currency: "USD", frequency: .monthly))

        // Nothing else: the largest charge in the next 60 days, a yearly one after December.
        let yearly = sub("Duolingo", Decimal(string: "59.99")!, frequency: .yearly, anchor: at(2027, 1, 10))
        let ahead = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input([renewed], [netflix, yearly]),
                                                        now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(ahead.finding, .largestAhead(.init(subscriptionId: yearly.id, name: "Duolingo", amount: Decimal(string: "59.99")!,
                                                          currency: "USD", date: at(2027, 1, 10))))
    }

    /// When the largest charge ahead is the one the line about what is coming already names, there is nothing to notice.
    func testNothingIsNoticedTwice() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input([event(.renewed, netflix, on: at(2026, 11, 8))], [netflix]),
                                                         now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(report.largestComing?.name, "Netflix")
        XCTAssertNil(report.finding)
    }

    // MARK: - Currencies

    func testMixedCurrenciesAreConvertedAndOnesWithoutARateAreCounted() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        let crave = sub("Crave", 20, currency: "CAD", anchor: at(2026, 12, 10))
        let odd = sub("Local gym", 50, currency: "XYZ", anchor: at(2026, 12, 12))
        let events = [event(.renewed, netflix, on: at(2026, 11, 8)), event(.renewed, crave, on: at(2026, 11, 10)),
                      event(.renewed, odd, on: at(2026, 11, 12))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix, crave, odd]),
                                                         now: at(2026, 12, 1, 10), calendar: cal))
        XCTAssertEqual(report.paid, .init(amount: Decimal(string: "25.49")!, currency: "USD", converted: true))
        XCTAssertEqual(report.notInTotal, 1)
        XCTAssertEqual(report.charges.count, 3)
    }

    // MARK: - Month boundaries

    /// The month is the billing calendar's: a charge late on the 30th is November's, one just after
    /// midnight is December's, in Toronto, across the clock change of 1 November.
    func testTheMonthEndsAtMidnightInTheBillingCalendar() throws {
        let a = sub("A", 10, anchor: nil), b = sub("B", 20, anchor: nil), c = sub("C", 40, anchor: nil)
        let events = [event(.renewed, a, on: at(2026, 11, 1, 0, 30)), event(.renewed, b, on: at(2026, 11, 30, 23, 30)),
                      event(.renewed, c, on: at(2026, 12, 1, 0, 30)), event(.renewed, c, on: at(2026, 10, 31, 23, 30))]
        let november = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 15), input: input(events, [a, b, c]), now: at(2026, 12, 2), calendar: cal))
        XCTAssertEqual(november.charges.map(\.name), ["A", "B"])
        XCTAssertEqual(november.paid.amount, 30)
        XCTAssertEqual(november.previous?.amount, 40, "October's charge late on the 31st")
    }

    /// Before the month is over, the rest of it comes from the renewal schedule: what the notice on
    /// the 1st is written from when it is planned.
    func testWhileTheMonthIsOpenTheScheduleFillsTheRest() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 11, 8))
        let spotify = sub("Spotify", Decimal(string: "10.99")!, anchor: at(2026, 11, 28))
        let events = [event(.renewed, netflix, on: at(2026, 11, 8))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix, spotify]),
                                                         now: at(2026, 11, 20, 9), calendar: cal))
        XCTAssertEqual(report.charges.map(\.name), ["Netflix", "Spotify"])
        XCTAssertEqual(report.charges.map(\.date), [at(2026, 11, 8), at(2026, 11, 28)])
        XCTAssertEqual(report.coming.map(\.date), [at(2026, 12, 8), at(2026, 12, 28)])
    }

    func testAFreeTrialChargesWhenItEndsAndRenewsAfter() {
        let trial = sub("Disney+", Decimal(string: "7.99")!, anchor: at(2026, 12, 3), status: .trial, trialEnds: at(2026, 12, 3))
        let planned = MonthlyCheckIn.planned([trial], from: at(2026, 12, 1), to: at(2027, 2, 1, 0), calendar: cal)
        XCTAssertEqual(planned.map(\.date), [at(2026, 12, 3), at(2027, 1, 3)], "one first charge, then monthly")
    }

    // MARK: - The words

    /// The notice on the 1st: the month, its total and its count, then what changed, from the report alone.
    func testTheNoticeSaysTheTotalAndWhatChanged() throws {
        let netflix = sub("Netflix", Decimal(string: "17.99")!, anchor: at(2026, 12, 8))
        let events = [event(.renewed, netflix, on: at(2026, 10, 8), amount: Decimal(string: "15.49")!),
                      event(.priceChanged, netflix, on: at(2026, 11, 3), previous: Decimal(string: "15.49")!),
                      event(.renewed, netflix, on: at(2026, 11, 8))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix]), now: at(2026, 12, 1, 10), calendar: cal))
        func money(_ figure: String) -> String { MoneyFormat.string(Decimal(string: figure)!, "USD") }
        let november = CheckInWords.month(report.month), october = CheckInWords.month(report.previousMonth)
        XCTAssertEqual(CheckInWords.noticeTitle(report), "\(november): \(money("17.99")) across 1 charge")
        XCTAssertEqual(CheckInWords.noticeBody(report), "\(money("2.50")) more than \(october). Netflix went up to \(money("17.99")).")
        XCTAssertEqual(CheckInWords.decisions(report), "Kept 0, cancelled 0. 1 renewal went through with no decision.")
    }

    /// With nothing to compare and nothing that changed, the notice says what the check-in leads to.
    func testANoticeWithNothingChangedPointsAhead() throws {
        let netflix = sub("Netflix", Decimal(string: "15.49")!, anchor: at(2026, 12, 8))
        let spotify = sub("Spotify", Decimal(string: "10.99")!, anchor: at(2026, 12, 20))
        let events = [event(.renewed, netflix, on: at(2026, 11, 8)), event(.renewed, spotify, on: at(2026, 11, 20))]
        let report = try XCTUnwrap(MonthlyCheckIn.report(for: at(2026, 11, 1), input: input(events, [netflix, spotify]), now: at(2026, 12, 1, 10), calendar: cal))
        let total = MoneyFormat.string(Decimal(string: "26.48")!, "USD")
        XCTAssertEqual(CheckInWords.noticeTitle(report), "\(CheckInWords.month(report.month)): \(total) across 2 charges")
        XCTAssertEqual(CheckInWords.noticeBody(report), "See what renews in \(CheckInWords.month(report.nextMonth)).")
    }

    /// A check-in's months are the billing calendar's: Gregorian, in the reader's language, whatever
    /// calendar the iPhone shows (a Saudi iPhone shows the Hijri one).
    func testMonthsAreNamedInTheBillingCalendar() {
        let november = Calendar.billing.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        XCTAssertEqual(CheckInWords.month(november, locale: Locale(identifier: "en_US")), "November")
        XCTAssertEqual(CheckInWords.month(november, locale: Locale(identifier: "de_DE")), "November")
        let saudi = Locale(identifier: "ar_SA@calendar=islamic-umalqura")
        XCTAssertEqual(CheckInWords.month(november, locale: saudi),
                       november.formatted(Date.FormatStyle(locale: Locale(identifier: "ar"), calendar: Calendar(identifier: .gregorian),
                                                           timeZone: Calendar.billing.timeZone).month(.wide)))
        // What a Saudi iPhone's own calendar calls the month 1 November falls in.
        let hijri = november.formatted(Date.FormatStyle(locale: saudi, calendar: Calendar(identifier: .islamicUmmAlQura),
                                                        timeZone: Calendar.billing.timeZone).month(.wide))
        XCTAssertNotEqual(CheckInWords.month(november, locale: saudi), hijri, "not the Hijri month")
        XCTAssertEqual(CheckInWords.monthYear(november, locale: Locale(identifier: "en_US")), "Nov 2026")
    }

    // MARK: - When it is asked for

    func testTheNoticeIsOnTheFirstAtHalfPastNine() {
        XCTAssertEqual(MonthlyCheckIn.noticeDate(after: at(2026, 11, 29, 15), calendar: cal), at(2026, 12, 1, 9, 30))
        XCTAssertEqual(MonthlyCheckIn.noticeDate(after: at(2026, 12, 1, 9), calendar: cal), at(2026, 12, 1, 9, 30))
        XCTAssertEqual(MonthlyCheckIn.noticeDate(after: at(2026, 12, 1, 9, 30), calendar: cal), at(2027, 1, 1, 9, 30))
    }

    func testHomeShowsItInTheFirstWeekOnly() {
        XCTAssertTrue(MonthlyCheckIn.isFirstWeek(at(2026, 12, 1, 0, 5), calendar: cal))
        XCTAssertTrue(MonthlyCheckIn.isFirstWeek(at(2026, 12, 7, 23), calendar: cal))
        XCTAssertFalse(MonthlyCheckIn.isFirstWeek(at(2026, 12, 8, 0, 1), calendar: cal))
    }
}
