#if DEBUG
import Foundation

/// DEBUG only: months of history for the screens that read it, put in by launch arguments
/// (`--demo-decide-later`, `--demo-checkin`). Dates are worked out from the demo list's own renewal
/// days, so every charge recorded is one its schedule really has.
@MainActor
enum DemoHistory {

    /// A demo list starts with nothing put off and no check-in opened: what an earlier launch left
    /// would otherwise show on this one.
    static func startFresh() {
        DecideLaterLog.shared.removeAll()
        UserDefaults.standard.removeObject(forKey: CheckInCenter.openedKey)
    }

    /// The renewals of `sub` before `now`, the newest first, `count` of them at most.
    private static func pastRenewals(of sub: Subscription, before now: Date, count: Int, calendar: Calendar) -> [Date] {
        guard let anchor = sub.nextBillingDate, case .months(let step) = sub.billingFrequency.step else { return [] }
        return (1...count).compactMap { calendar.date(byAdding: .month, value: -step * $0, to: anchor) }
            .map { calendar.noon(of: $0) }
            .filter { $0 < now }
    }

    /// `--demo-decide-later`: Netflix was put off four days before a renewal two months ago, and has
    /// renewed twice since, so its verdict shows what waiting has cost.
    static func seedPutOff(now: Date = Date(), calendar: Calendar = .billing) {
        guard let netflix = SubscriptionStore.shared.subscriptions.first(where: { $0.name == "Netflix" }) else { return }
        let renewals = pastRenewals(of: netflix, before: now, count: 2, calendar: calendar)
        guard let earliest = renewals.min(),
              let putOff = calendar.date(byAdding: .day, value: -4, to: earliest),
              let askDay = calendar.date(byAdding: .day, value: 1, to: putOff),
              let askAt = calendar.date(bySettingHour: DecideLater.askHour, minute: 0, second: 0, of: askDay) else { return }
        DecideLaterLog.shared.record(DecideLater.Deferral(subscriptionId: netflix.id, deferredOn: putOff, askAt: askAt,
                                                          renewalDay: calendar.dayStamp(earliest)))
        for day in renewals.reversed() { LifecycleEventLog.shared.record(.renewed, for: netflix, date: day) }
    }

    /// `--demo-checkin`: three months of renewals for the demo list, a price rise this month, one
    /// renewal kept and one subscription cancelled, so a check-in has every line to show.
    static func seedCheckIn(now: Date = Date(), calendar: Calendar = .billing) {
        let store = SubscriptionStore.shared
        let log = LifecycleEventLog.shared
        guard !log.events.contains(where: { $0.kind == .renewed }) else { return }
        var charges: [(Subscription, Date)] = []
        for sub in store.subscriptions where sub.renewsAutomatically {
            for day in pastRenewals(of: sub, before: now, count: 3, calendar: calendar) { charges.append((sub, day)) }
        }
        if let first = charges.map(\.1).min(), let netflix = store.subscriptions.first(where: { $0.name == "Netflix" }) {
            log.record(.added, for: netflix, date: calendar.date(byAdding: .day, value: -3, to: first) ?? first)
        }
        for (sub, day) in charges.sorted(by: { $0.1 < $1.1 }) { log.record(.renewed, for: sub, date: day) }
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        if let spotify = store.subscriptions.first(where: { $0.name == "Spotify" }) {
            log.record(.priceChanged, for: spotify, date: max(monthStart, calendar.date(byAdding: .day, value: -3, to: now) ?? now),
                       previousAmount: spotify.amount - 1)
        }
        if let netflix = store.subscriptions.first(where: { $0.name == "Netflix" }),
           let renewal = pastRenewals(of: netflix, before: now, count: 1, calendar: calendar).first, renewal >= monthStart {
            log.record(.kept, for: netflix, date: calendar.date(byAdding: .hour, value: -26, to: renewal) ?? renewal, renewalDate: renewal)
        }
        let gym = Subscription(name: "ClassPass", category: "Health & Fitness", amount: 49, currency: CurrencyManager.shared.selectedCurrency,
                               billingFrequency: .monthly, nextBillingDate: calendar.date(byAdding: .day, value: 20, to: now))
        log.record(.cancelled, for: gym, date: max(monthStart, calendar.date(byAdding: .day, value: -2, to: now) ?? now),
                   renewalDate: gym.nextBillingDate)
    }
}
#endif
