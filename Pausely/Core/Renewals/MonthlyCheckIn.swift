import Foundation

/// The monthly check-in: a short account of one month, from the person's own history and list only.
/// What was paid, how that compares with the month before, the decisions made, one thing worth
/// noticing, what is coming in the month after, and a running count of decisions. Every figure is
/// added up from recorded charges and the renewal schedule; nothing is estimated. A month with no
/// charges has no check-in. Pure: takes `now` and a calendar.
enum MonthlyCheckIn {

    /// Amounts added up in the display currency. `converted` when at least one was in another currency.
    struct Total: Equatable {
        let amount: Decimal
        let currency: String
        let converted: Bool
    }

    /// One charge, in the subscription's own currency.
    struct Charge: Equatable {
        let subscriptionId: UUID
        let name: String
        let amount: Decimal
        let currency: String
        /// The charge day, at local noon.
        let date: Date
    }

    /// The one thing the check-in points out, chosen in this order from what really happened.
    enum Finding: Equatable {
        /// A price that went up that month (the largest rise).
        case priceRose(name: String, from: Decimal, to: Decimal, currency: String, on: Date)
        /// A free trial that became paid that month (the largest).
        case trialBecamePaid(Charge)
        /// Subscriptions charging at once in the same kind (`OverlapDetector`, as Insights shows them).
        case overlap(kind: String, names: [String], monthly: Total)
        /// A subscription its owner logged no time on for that month (the most expensive).
        case noHoursLogged(name: String, amount: Decimal, currency: String, frequency: BillingFrequency)
        /// The largest charge in the next 60 days.
        case largestAhead(Charge)
    }

    /// Kept and cancelled, counted from the first thing Pausely recorded.
    struct Running: Equatable {
        let since: Date
        let kept: Int
        let cancelled: Int
        var decisions: Int { kept + cancelled }
    }

    struct Report: Equatable {
        /// The first moment of the month.
        let month: Date
        /// What was paid that month: renewals, and free trials that became paid. Recorded ones, and,
        /// while the month is not over, the ones the renewal schedule still has in it.
        let charges: [Charge]
        let paid: Total
        /// Charges in a currency with no rate, left out of `paid` and said so.
        let notInTotal: Int
        /// The first moment of the month before, and what it was charged, when it had charges.
        let previousMonth: Date
        let previous: Total?
        let kept: Int
        let cancelled: Int
        /// Charges that went through without a decision.
        let undecided: Int
        let finding: Finding?
        /// The first moment of the month after.
        let nextMonth: Date
        /// What is still to come in the month after, soonest first.
        let coming: [Charge]
        let comingTotal: Total
        let largestComing: Charge?
        /// The first of those not kept yet: what "Review what renews" opens.
        let firstAwaiting: Charge?
        let running: Running?

        /// Paid this month less the month before, when the month before had charges.
        var change: Decimal? { previous.map { paid.amount - $0.amount } }
    }

    /// Everything a check-in is made from.
    struct Input {
        var events: [LifecycleEvent]
        var subscriptions: [Subscription]
        var displayCurrency: String
        var rates: CurrencyRates
        /// Minutes typed in for the month, by subscription (`UsageLog`); a subscription with none typed is absent.
        var minutesLogged: [UUID: Int] = [:]
        /// What Insights reports as overlapping right now, largest first.
        var overlaps: [OverlapDetector.Group] = []
    }

    static let aheadDays = 60

    /// When the check-in is offered on Home: the first seven days of a month.
    static func isFirstWeek(_ now: Date, calendar: Calendar = .billing) -> Bool {
        calendar.component(.day, from: now) <= 7
    }

    /// The next notification: half past nine on the 1st, after `now`.
    static func noticeDate(after now: Date, calendar: Calendar = .billing) -> Date? {
        guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start,
              let thisMonth = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: monthStart) else { return nil }
        if thisMonth > now { return thisMonth }
        return calendar.date(byAdding: .month, value: 1, to: monthStart)
            .flatMap { calendar.date(bySettingHour: 9, minute: 30, second: 0, of: $0) }
    }

    /// The check-in for the month `month` falls in, or nil when that month has no charges.
    static func report(for month: Date, input: Input, now: Date, calendar: Calendar = .billing) -> Report? {
        guard let span = calendar.dateInterval(of: .month, for: month),
              let nextSpan = calendar.dateInterval(of: .month, for: span.end),
              let previousStart = calendar.date(byAdding: .month, value: -1, to: span.start),
              let previousSpan = calendar.dateInterval(of: .month, for: previousStart) else { return nil }
        // Recorded up to now; the schedule from now to the end of the month.
        let cut = min(max(now, span.start), span.end)
        let recorded = recordedCharges(input.events, from: span.start, to: cut)
        let charges = (recorded + planned(input.subscriptions, from: cut, to: span.end, calendar: calendar))
            .sorted { ($0.date, $0.name) < ($1.date, $1.name) }
        guard !charges.isEmpty else { return nil }

        let (paid, notInTotal) = total(charges, input)
        let before = recordedCharges(input.events, from: previousSpan.start, to: min(previousSpan.end, max(now, previousSpan.start)))
        let decided = input.events.filter { $0.date >= span.start && $0.date < cut }
        let keptKeys = RenewalDecisions.keptKeys(in: input.events, calendar: calendar)
        let undecided = recorded.filter { !keptKeys.contains(RenewalDecisions.key($0.subscriptionId, $0.date, calendar)) }.count

        let comingFrom = max(nextSpan.start, now)
        let coming = planned(input.subscriptions, from: comingFrom, to: nextSpan.end, calendar: calendar)
            .sorted { ($0.date, $0.name) < ($1.date, $1.name) }
        let largestComing = largest(coming, input)
        let firstAwaiting = coming.first { !keptKeys.contains(RenewalDecisions.key($0.subscriptionId, $0.date, calendar)) }

        var running: Running?
        if let first = input.events.map(\.date).min() {
            let kept = input.events.filter { $0.kind == .kept }.count
            let cancelled = input.events.filter { $0.kind == .cancelled }.count
            if kept + cancelled > 0 { running = Running(since: first, kept: kept, cancelled: cancelled) }
        }

        return Report(
            month: span.start,
            charges: charges,
            paid: paid,
            notInTotal: notInTotal,
            previousMonth: previousSpan.start,
            previous: before.isEmpty ? nil : total(before, input).0,
            kept: decided.filter { $0.kind == .kept }.count,
            cancelled: decided.filter { $0.kind == .cancelled }.count,
            undecided: undecided,
            finding: finding(in: span.start..<cut, input: input, largestComing: largestComing, now: now, calendar: calendar),
            nextMonth: nextSpan.start,
            coming: coming,
            comingTotal: total(coming, input).0,
            largestComing: largestComing,
            firstAwaiting: firstAwaiting,
            running: running
        )
    }

    // MARK: - Charges

    /// Renewals and trials that became paid, recorded from `start` up to (not including) `end`.
    static func recordedCharges(_ events: [LifecycleEvent], from start: Date, to end: Date) -> [Charge] {
        events.filter { ($0.kind == .renewed || $0.kind == .trialEnded) && $0.date >= start && $0.date < end }
            .map { Charge(subscriptionId: $0.subscriptionId, name: $0.subscriptionName, amount: $0.amount,
                          currency: $0.currency, date: $0.date) }
    }

    /// The charges the renewal schedule has from `start` up to (not including) `end`: a trial charges
    /// when it ends, then renews from its anchor; cancelled ones and ones without a date have none.
    static func planned(_ subscriptions: [Subscription], from start: Date, to end: Date,
                        calendar: Calendar = .billing) -> [Charge] {
        guard end > start else { return [] }
        var result: [Charge] = []
        func add(_ sub: Subscription, _ day: Date) {
            result.append(Charge(subscriptionId: sub.id, name: sub.name, amount: sub.amount, currency: sub.currency, date: day))
        }
        for sub in subscriptions where sub.renewsAutomatically {
            var trialEndDay: Date?
            if sub.status == .trial, let trialEnd = sub.trialEndsAt {
                let day = calendar.noon(of: trialEnd)
                trialEndDay = calendar.startOfDay(for: trialEnd)
                if day >= start, day < end { add(sub, day) }
            }
            guard let anchor = sub.nextBillingDate else { continue }
            for day in RenewalSchedule.upcomingRenewals(anchor: anchor, frequency: sub.billingFrequency,
                                                        onOrAfter: start, count: 60, calendar: calendar) {
                guard day < end else { break }
                guard day >= start else { continue }
                // The trial's own end is its first charge; the renewals are the ones after it.
                if let trialEndDay, calendar.startOfDay(for: day) <= trialEndDay { continue }
                add(sub, day)
            }
        }
        return result
    }

    /// The sum in the display currency, and how many charges had no rate to convert with.
    static func total(_ charges: [Charge], _ input: Input) -> (Total, Int) {
        let display = MoneyFormat.normalizedCode(input.displayCurrency)
        var sum: Decimal = 0
        var converted = false
        var missing = 0
        for charge in charges {
            guard let value = input.rates.convert(charge.amount, from: charge.currency, to: input.displayCurrency) else {
                missing += 1
                continue
            }
            sum += value
            if MoneyFormat.normalizedCode(charge.currency) != display { converted = true }
        }
        return (Total(amount: sum, currency: input.displayCurrency, converted: converted), missing)
    }

    /// The charge worth the most in the display currency; the soonest of equal ones.
    static func largest(_ charges: [Charge], _ input: Input) -> Charge? {
        func value(_ charge: Charge) -> Decimal {
            input.rates.convert(charge.amount, from: charge.currency, to: input.displayCurrency) ?? -1
        }
        return charges.max { lhs, rhs in
            let l = value(lhs), r = value(rhs)
            return l != r ? l < r : lhs.date > rhs.date
        }
    }

    // MARK: - The one thing to notice

    static func finding(in month: Range<Date>, input: Input, largestComing: Charge?, now: Date,
                        calendar: Calendar) -> Finding? {
        func inDisplay(_ amount: Decimal, _ currency: String) -> Decimal {
            input.rates.convert(amount, from: currency, to: input.displayCurrency) ?? amount
        }
        let rises = input.events.filter { event in
            guard event.kind == .priceChanged, month.contains(event.date), let before = event.previousAmount else { return false }
            return event.amount > before
        }
        if let rise = rises.max(by: { lhs, rhs in
            let l = inDisplay(lhs.amount - (lhs.previousAmount ?? 0), lhs.currency)
            let r = inDisplay(rhs.amount - (rhs.previousAmount ?? 0), rhs.currency)
            return l != r ? l < r : lhs.date < rhs.date
        }), let from = rise.previousAmount {
            return .priceRose(name: rise.subscriptionName, from: from, to: rise.amount, currency: rise.currency, on: rise.date)
        }
        let trials = input.events.filter { $0.kind == .trialEnded && month.contains($0.date) }
            .map { Charge(subscriptionId: $0.subscriptionId, name: $0.subscriptionName, amount: $0.amount, currency: $0.currency, date: $0.date) }
        if let trial = largest(trials, input) { return .trialBecamePaid(trial) }
        if let group = input.overlaps.first {
            return .overlap(kind: group.cluster.title, names: group.subscriptions.map(\.name),
                            monthly: Total(amount: group.monthlyTotal, currency: input.displayCurrency, converted: group.isConverted))
        }
        let unused = input.subscriptions.charging.filter { input.minutesLogged[$0.id] == 0 }
        if let idle = unused.max(by: { inDisplay($0.monthlyCost, $0.currency) < inDisplay($1.monthlyCost, $1.currency) }) {
            return .noHoursLogged(name: idle.name, amount: idle.amount, currency: idle.currency, frequency: idle.billingFrequency)
        }
        guard let horizon = calendar.date(byAdding: .day, value: aheadDays, to: now),
              let ahead = largest(planned(input.subscriptions, from: now, to: horizon, calendar: calendar), input) else { return nil }
        // The line about what is coming already names it.
        if let largestComing, largestComing.subscriptionId == ahead.subscriptionId,
           calendar.isDate(largestComing.date, inSameDayAs: ahead.date) { return nil }
        return .largestAhead(ahead)
    }
}

extension Calendar {
    /// "2026-11": a month as text, the same in every time zone and calendar.
    func monthStamp(_ date: Date) -> String {
        let parts = dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
}
