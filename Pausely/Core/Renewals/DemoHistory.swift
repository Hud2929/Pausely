#if DEBUG
import Foundation

/// DEBUG only: months of history for the screens that read it, put in by launch arguments
/// (`--demo-decide-later`). Dates are worked out from the demo list's own renewal
/// days, so every charge recorded is one its schedule really has.
@MainActor
enum DemoHistory {

    /// A demo list starts with nothing put off: what an earlier launch left
    /// would otherwise show on this one.
    static func startFresh() {
        DecideLaterLog.shared.removeAll()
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
}
#endif
