import Foundation

/// "Decide later" with a time: when Pausely may ask again about a renewal, what was put off, and the
/// two lines a verdict can print about waiting. Pure: takes `now` and a calendar.
enum DecideLater {

    /// When to be asked again. Each is at ten in the morning, on a day before the renewal's own day:
    /// asked on the day itself, the charge may already have gone through.
    enum When: String, Codable, CaseIterable, Equatable {
        case tomorrow
        /// The coming Saturday. Not offered on a Saturday or a Sunday, or when the renewal comes first.
        case thisWeekend
        /// Only when the renewal is at least two days away.
        case dayBeforeRenewal
    }

    struct Choice: Equatable {
        let when: When
        let askAt: Date
    }

    static let askHour = 10

    /// Up to three times to be asked, in the order the sheet lists them. Two that fall on the same day
    /// are one choice (the first named). None when the renewal is today or tomorrow: there is no later
    /// day to ask before it charges.
    static func choices(now: Date, renewal: Date, calendar: Calendar = .billing) -> [Choice] {
        let today = calendar.startOfDay(for: now)
        let renewalDay = calendar.startOfDay(for: renewal)
        func at10(_ day: Date) -> Date? {
            calendar.date(bySettingHour: askHour, minute: 0, second: 0, of: day)
        }
        func plus(_ days: Int, _ day: Date) -> Date? {
            calendar.date(byAdding: .day, value: days, to: day).map { calendar.startOfDay(for: $0) }
        }
        var candidates: [(When, Date)] = []
        if let tomorrow = plus(1, today) { candidates.append((.tomorrow, tomorrow)) }
        let weekday = calendar.component(.weekday, from: today)   // 1 Sunday … 7 Saturday (Gregorian)
        if weekday != 1, weekday != 7, let saturday = plus(7 - weekday, today) {
            candidates.append((.thisWeekend, saturday))
        }
        if let dayBefore = plus(-1, renewalDay), calendar.calendarDays(from: today, to: renewalDay) >= 2 {
            candidates.append((.dayBeforeRenewal, dayBefore))
        }
        var seen: Set<Date> = []
        var result: [Choice] = []
        for (when, day) in candidates where day > today && day < renewalDay && !seen.contains(day) {
            guard let ask = at10(day), ask > now else { continue }
            seen.insert(day)
            result.append(Choice(when: when, askAt: ask))
        }
        return result
    }

    /// One "Decide later" with a time: which subscription, when it was put off, when to ask, and the
    /// renewal it was about (its day stamp, as on a reminder).
    struct Deferral: Codable, Equatable {
        let subscriptionId: UUID
        let deferredOn: Date
        let askAt: Date
        let renewalDay: String
    }

    /// The deferrals still standing: made after that subscription was last kept, cancelled or removed.
    /// A decision clears what was put off before it.
    static func standing(_ deferrals: [Deferral], events: [LifecycleEvent]) -> [Deferral] {
        var lastDecision: [UUID: Date] = [:]
        for event in events where [.kept, .cancelled, .deleted].contains(event.kind) {
            lastDecision[event.subscriptionId] = max(lastDecision[event.subscriptionId] ?? .distantPast, event.date)
        }
        return deferrals.filter { $0.deferredOn > (lastDecision[$0.subscriptionId] ?? .distantPast) }
    }

    /// The asks still to come: for each subscription, its latest standing choice, if it is ahead.
    static func asks(_ deferrals: [Deferral], events: [LifecycleEvent], now: Date) -> [Deferral] {
        var latest: [UUID: Deferral] = [:]
        for deferral in standing(deferrals, events: events) {
            if let known = latest[deferral.subscriptionId], known.deferredOn >= deferral.deferredOn { continue }
            latest[deferral.subscriptionId] = deferral
        }
        return latest.values.filter { $0.askAt > now }.sorted { ($0.askAt, $0.subscriptionId.uuidString) < ($1.askAt, $1.subscriptionId.uuidString) }
    }

    /// The one line a verdict prints about waiting, when it has one.
    enum WaitingLine: Equatable {
        /// "You first put this off on {since}. It has charged {charged} since." What renewed (or a free
        /// trial that became paid) after the first standing deferral, in the subscription's currency;
        /// `converted` when a charge in another currency was converted to add it up.
        case costOfWaiting(since: Date, charged: Decimal, currency: String, converted: Bool)
        /// "What you've already paid is spent either way. This decides the next {amount} on {on}."
        /// For a yearly plan with a renewal ahead.
        case nextCharge(amount: Decimal, currency: String, on: Date)
    }

    static func waitingLine(for sub: Subscription, deferrals: [Deferral], events: [LifecycleEvent],
                            rates: CurrencyRates, now: Date, calendar: Calendar = .billing) -> WaitingLine? {
        let mine = standing(deferrals, events: events).filter { $0.subscriptionId == sub.id }
        if let first = mine.map(\.deferredOn).min() {
            let charges = events.filter {
                $0.subscriptionId == sub.id && ($0.kind == .renewed || $0.kind == .trialEnded)
                    && $0.date > first && $0.date <= now
            }
            if !charges.isEmpty {
                var total: Decimal = 0
                var converted = false
                var convertible = true
                for charge in charges {
                    if MoneyFormat.normalizedCode(charge.currency) == MoneyFormat.normalizedCode(sub.currency) {
                        total += charge.amount
                    } else if let value = rates.convert(charge.amount, from: charge.currency, to: sub.currency) {
                        total += value
                        converted = true
                    } else {
                        convertible = false
                    }
                }
                // A sum that leaves a charge out would say less than was paid: no line at all instead.
                if convertible {
                    return .costOfWaiting(since: first, charged: total, currency: sub.currency, converted: converted)
                }
                return nil
            }
        }
        guard sub.billingFrequency == .yearly,
              let charge = RenewalDecisions.upcomingCharge(for: sub, now: now, calendar: calendar),
              !charge.isTrialEnd else { return nil }
        return .nextCharge(amount: sub.amount, currency: sub.currency, on: charge.date)
    }
}
