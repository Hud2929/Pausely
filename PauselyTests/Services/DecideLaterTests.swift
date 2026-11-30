import XCTest
@testable import Pausely

/// "Decide later" asks when: the times it offers, the reminder it plans, what a decision clears, and
/// the one line a verdict prints about waiting.
final class DecideLaterTests: XCTestCase {

    /// A calendar with daylight saving time, as the engineering rules ask.
    private var cal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func sub(_ name: String = "Netflix", amount: Decimal = Decimal(string: "15.49")!, currency: String = "USD",
                     frequency: BillingFrequency = .monthly, anchor: Date? = nil) -> Subscription {
        Subscription(name: name, amount: amount, currency: currency, billingFrequency: frequency,
                     nextBillingDate: anchor, notifyBeforeDays: 3)
    }

    private func event(_ kind: LifecycleEvent.Kind, _ sub: Subscription, on date: Date,
                       amount: Decimal? = nil, currency: String? = nil) -> LifecycleEvent {
        LifecycleEvent(id: UUID(), kind: kind, subscriptionId: sub.id, subscriptionName: sub.name, date: date,
                       amount: amount ?? sub.amount, currency: currency ?? sub.currency, frequency: sub.billingFrequency)
    }

    // MARK: - The times offered

    /// Tuesday 1 December 2026; the renewal is the next Tuesday.
    func testAWeekAwayAllThreeAreOffered() {
        let choices = DecideLater.choices(now: at(2026, 12, 1, 15), renewal: at(2026, 12, 8), calendar: cal)
        XCTAssertEqual(choices, [
            .init(when: .tomorrow, askAt: at(2026, 12, 2, 10)),
            .init(when: .thisWeekend, askAt: at(2026, 12, 5, 10)),
            .init(when: .dayBeforeRenewal, askAt: at(2026, 12, 7, 10)),
        ])
    }

    /// The renewal on Friday comes before Saturday: the weekend is not offered.
    func testTheWeekendIsNotOfferedWhenTheRenewalComesFirst() {
        let choices = DecideLater.choices(now: at(2026, 12, 1, 9), renewal: at(2026, 12, 4), calendar: cal)
        XCTAssertEqual(choices.map(\.when), [.tomorrow, .dayBeforeRenewal])
        // On the Saturday itself, asking that morning would be on the renewal day.
        XCTAssertEqual(DecideLater.choices(now: at(2026, 12, 1, 9), renewal: at(2026, 12, 5), calendar: cal).map(\.when),
                       [.tomorrow, .dayBeforeRenewal])
    }

    func testOnASaturdayOrASundayThereIsNoWeekendToOffer() {
        for today in [at(2026, 12, 5, 9), at(2026, 12, 6, 9)] {
            XCTAssertFalse(DecideLater.choices(now: today, renewal: at(2026, 12, 20), calendar: cal).map(\.when).contains(.thisWeekend))
        }
    }

    /// Two days away, tomorrow is the day before: one choice, not two for the same morning.
    func testTwoTimesOnOneDayAreOneChoice() {
        let choices = DecideLater.choices(now: at(2026, 12, 1, 9), renewal: at(2026, 12, 3), calendar: cal)
        XCTAssertEqual(choices, [.init(when: .tomorrow, askAt: at(2026, 12, 2, 10))])
        // A Friday: tomorrow is Saturday.
        XCTAssertEqual(DecideLater.choices(now: at(2026, 12, 4, 9), renewal: at(2026, 12, 15), calendar: cal).map(\.when),
                       [.tomorrow, .dayBeforeRenewal])
    }

    /// Renewing today or tomorrow there is no later day to ask before it charges.
    func testNothingIsOfferedWhenTheRenewalIsTodayOrTomorrow() {
        XCTAssertEqual(DecideLater.choices(now: at(2026, 12, 1, 9), renewal: at(2026, 12, 2), calendar: cal), [])
        XCTAssertEqual(DecideLater.choices(now: at(2026, 12, 1, 9), renewal: at(2026, 12, 1), calendar: cal), [])
    }

    /// The clocks go back in Toronto on 1 November 2026: ten in the morning is still ten.
    func testTheAskIsAtTenAcrossTheClockChange() {
        let choices = DecideLater.choices(now: at(2026, 10, 31, 20), renewal: at(2026, 11, 6), calendar: cal)
        XCTAssertEqual(choices.first, .init(when: .tomorrow, askAt: at(2026, 11, 1, 10)))
        XCTAssertEqual(cal.component(.hour, from: choices[0].askAt), 10)
    }

    // MARK: - What a decision clears

    func testKeepingCancellingOrRemovingClearsWhatWasPutOffBefore() {
        let netflix = sub(), spotify = sub("Spotify")
        let early = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 11, 1), askAt: at(2026, 11, 2, 10), renewalDay: "2026-11-05")
        let late = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 11, 20), askAt: at(2026, 11, 21, 10), renewalDay: "2026-12-05")
        let other = DecideLater.Deferral(subscriptionId: spotify.id, deferredOn: at(2026, 11, 1), askAt: at(2026, 11, 2, 10), renewalDay: "2026-11-12")
        for kind in [LifecycleEvent.Kind.kept, .cancelled, .deleted] {
            let events = [event(kind, netflix, on: at(2026, 11, 4))]
            XCTAssertEqual(DecideLater.standing([early, late, other], events: events), [late, other], "\(kind)")
        }
        XCTAssertEqual(DecideLater.standing([early, late, other], events: [event(.renewed, netflix, on: at(2026, 11, 5))]),
                       [early, late, other], "a renewal is not a decision")
    }

    /// One ask per subscription, the latest chosen, and only while it is ahead.
    func testTheAskIsTheLatestChoiceStillAhead() {
        let netflix = sub()
        let first = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 11, 1), askAt: at(2026, 11, 3, 10), renewalDay: "2026-11-05")
        let second = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 11, 2), askAt: at(2026, 11, 4, 10), renewalDay: "2026-11-05")
        XCTAssertEqual(DecideLater.asks([first, second], events: [], now: at(2026, 11, 2, 12)), [second])
        XCTAssertEqual(DecideLater.asks([first, second], events: [], now: at(2026, 11, 4, 11)), [])
    }

    // MARK: - The reminder

    func testAChosenTimeIsOneReminderThroughThePlanner() {
        let netflix = sub(anchor: at(2026, 12, 8))
        let ask = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 12, 1, 15), askAt: at(2026, 12, 5, 10), renewalDay: "2026-12-08")
        let plan = ReminderPlanner.plan(for: [netflix], now: at(2026, 12, 1, 16), calendar: cal, asks: [ask])
        let asks = plan.filter { $0.kind == .decideLater }
        XCTAssertEqual(asks.count, 1)
        XCTAssertEqual(asks.first?.fireDate, at(2026, 12, 5, 10))
        XCTAssertEqual(asks.first?.eventDate, at(2026, 12, 8))
        // Kept since: no ask about that charge.
        let kept: Set<String> = [RenewalDecisions.key(netflix.id, at(2026, 12, 8), cal)]
        XCTAssertTrue(ReminderPlanner.plan(for: [netflix], now: at(2026, 12, 1, 16), calendar: cal, kept: kept, asks: [ask])
            .filter { $0.kind == .decideLater }.isEmpty)
        // "Remind me: Off" means no reminders of any kind.
        var off = netflix
        off.notifyBeforeDays = 0
        XCTAssertTrue(ReminderPlanner.plan(for: [off], now: at(2026, 12, 1, 16), calendar: cal, asks: [ask]).isEmpty)
    }

    @MainActor
    func testTheAskSaysWhatWasAskedForAndOpensTheVerdict() {
        let netflix = sub(anchor: at(2026, 12, 8))
        let reminder = ReminderPlanner.Reminder(identifier: "x", kind: .decideLater, subscriptionId: netflix.id,
                                                fireDate: at(2026, 12, 5, 10), eventDate: at(2026, 12, 8), daysBefore: 3)
        let content = ReminderScheduler.content(for: reminder, subscription: netflix)
        XCTAssertEqual(content.title, "Keep Netflix?")
        let day = DayText.date(at(2026, 12, 8), locale: L10n.locale, now: at(2026, 12, 5, 10))
        XCTAssertEqual(content.body, "You asked to decide on Netflix today. It renews \(day): \(MoneyFormat.string(Decimal(string: "15.49")!, "USD")).")
        XCTAssertEqual(content.categoryIdentifier, ReminderActions.decisionCategory)
        XCTAssertEqual(content.userInfo["subscription_id"] as? String, netflix.id.uuidString)
        XCTAssertEqual(content.userInfo["renewal_date"] as? String, "2026-12-08")
        XCTAssertEqual(content.interruptionLevel, .active, "never time-sensitive")
    }

    // MARK: - The line about waiting

    func testNoDeferralAndAMonthlyPlanHasNoLine() {
        let netflix = sub(anchor: at(2026, 12, 8))
        XCTAssertNil(DecideLater.waitingLine(for: netflix, deferrals: [], events: [], rates: .fallback, now: at(2026, 12, 1), calendar: cal))
    }

    func testADeferralWithNoRenewalSinceHasNoCostOfWaiting() {
        let netflix = sub(anchor: at(2026, 12, 8))
        let put = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 11, 20), askAt: at(2026, 11, 21, 10), renewalDay: "2026-12-08")
        let before = [event(.renewed, netflix, on: at(2026, 11, 8))]
        XCTAssertNil(DecideLater.waitingLine(for: netflix, deferrals: [put], events: before, rates: .fallback, now: at(2026, 12, 1), calendar: cal))
    }

    func testSeveralRenewalsSinceTheFirstDeferralAreAddedUp() {
        let netflix = sub(anchor: at(2026, 12, 8))
        let first = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 9, 6), askAt: at(2026, 9, 7, 10), renewalDay: "2026-09-08")
        let again = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 10, 6), askAt: at(2026, 10, 7, 10), renewalDay: "2026-10-08")
        let events = [event(.renewed, netflix, on: at(2026, 9, 8)), event(.renewed, netflix, on: at(2026, 10, 8), amount: Decimal(string: "16.49")!),
                      event(.renewed, netflix, on: at(2026, 11, 8), amount: Decimal(string: "16.49")!),
                      event(.renewed, sub("Spotify"), on: at(2026, 10, 12))]
        XCTAssertEqual(DecideLater.waitingLine(for: netflix, deferrals: [again, first], events: events, rates: .fallback, now: at(2026, 12, 1), calendar: cal),
                       .costOfWaiting(since: at(2026, 9, 6), charged: Decimal(string: "48.47")!, currency: "USD", converted: false))
    }

    /// A charge in another currency is converted through the money engine, and the line says "≈".
    func testAChargeInAnotherCurrencyIsConverted() {
        let netflix = sub(currency: "CAD", anchor: at(2026, 12, 8))
        let rates = CurrencyRates(perUSD: ["USD": 1, "CAD": 2])
        let put = DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: at(2026, 10, 1), askAt: at(2026, 10, 2, 10), renewalDay: "2026-10-08")
        let events = [event(.renewed, netflix, on: at(2026, 10, 8), amount: 10, currency: "USD"),
                      event(.renewed, netflix, on: at(2026, 11, 8), amount: 20, currency: "CAD")]
        XCTAssertEqual(DecideLater.waitingLine(for: netflix, deferrals: [put], events: events, rates: rates, now: at(2026, 12, 1), calendar: cal),
                       .costOfWaiting(since: at(2026, 10, 1), charged: 40, currency: "CAD", converted: true))
        // A currency with no rate: no sum that leaves a charge out.
        let unknown = [event(.renewed, netflix, on: at(2026, 10, 8), amount: 10, currency: "XYZ")]
        XCTAssertNil(DecideLater.waitingLine(for: netflix, deferrals: [put], events: unknown, rates: rates, now: at(2026, 12, 1), calendar: cal))
    }

    /// When every renewal so far came after the first deferral, the verdict prints the line about
    /// waiting instead of "Renewals since" with the same sum.
    @MainActor
    func testTheLineAboutWaitingStandsInForTheSameRenewals() {
        let sum = Decimal(string: "31.98")!
        let waited = DecideLater.WaitingLine.costOfWaiting(since: at(2026, 9, 30), charged: sum, currency: "USD", converted: false)
        XCTAssertTrue(DecideLaterPanel.covers(waited, renewedTotal: sum, currency: "USD"))
        XCTAssertFalse(DecideLaterPanel.covers(waited, renewedTotal: Decimal(string: "47.97")!, currency: "USD"), "renewals before it too")
        XCTAssertFalse(DecideLaterPanel.covers(.costOfWaiting(since: at(2026, 9, 30), charged: sum, currency: "USD", converted: true),
                                               renewedTotal: sum, currency: "USD"), "a converted sum is not the exact one")
        XCTAssertFalse(DecideLaterPanel.covers(.nextCharge(amount: sum, currency: "USD", on: at(2026, 12, 8)), renewedTotal: sum, currency: "USD"))
        XCTAssertFalse(DecideLaterPanel.covers(nil, renewedTotal: sum, currency: "USD"))
    }

    /// A yearly plan with nothing put off: what is paid is gone either way; the decision is the next charge.
    func testAYearlyPlanSaysWhatTheDecisionIsAbout() {
        let duolingo = sub("Duolingo", amount: Decimal(string: "59.99")!, frequency: .yearly, anchor: at(2027, 1, 10))
        XCTAssertEqual(DecideLater.waitingLine(for: duolingo, deferrals: [], events: [], rates: .fallback, now: at(2026, 12, 1), calendar: cal),
                       .nextCharge(amount: Decimal(string: "59.99")!, currency: "USD", on: at(2027, 1, 10)))
        // Put off, with a renewal since: the cost of waiting comes first (one line at a time).
        let put = DecideLater.Deferral(subscriptionId: duolingo.id, deferredOn: at(2025, 12, 20), askAt: at(2025, 12, 21, 10), renewalDay: "2026-01-10")
        let renewed = [event(.renewed, duolingo, on: at(2026, 1, 10))]
        XCTAssertEqual(DecideLater.waitingLine(for: duolingo, deferrals: [put], events: renewed, rates: .fallback, now: at(2026, 12, 1), calendar: cal),
                       .costOfWaiting(since: at(2025, 12, 20), charged: Decimal(string: "59.99")!, currency: "USD", converted: false))
    }
}
