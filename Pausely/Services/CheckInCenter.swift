import Foundation

/// Where the monthly check-in is read from: the person's own history, list, typed hours and rates on
/// this iPhone, handed to `MonthlyCheckIn`. Also what the Home row and the notification on the 1st need.
@MainActor
enum CheckInCenter {
    /// The month whose check-in was last opened ("2026-11"), so Home stops pointing at it.
    static let openedKey = "checkin_opened_month"
    static let notificationIdentifier = ReminderPlanner.identifierPrefix + "checkin"

    static func input(month: Date) -> MonthlyCheckIn.Input {
        let store = SubscriptionStore.shared
        let currencies = CurrencyManager.shared
        // What the free plan holds (FreePlanWatch) isn't counted: neither its charges nor its price changes.
        let held = FreePlanWatch.onHold(in: store.subscriptions)
        let counted: Set<LifecycleEvent.Kind> = [.renewed, .trialEnded, .priceChanged]
        return MonthlyCheckIn.Input(
            events: LifecycleEventLog.shared.events.filter { !(held.contains($0.subscriptionId) && counted.contains($0.kind)) },
            subscriptions: store.tracked,
            displayCurrency: currencies.selectedCurrency,
            rates: currencies.rates,
            minutesLogged: UsageLog.shared.minutesLogged(for: store.tracked, inMonthOf: month),
            overlaps: OverlapDetector.groups(in: store.tracked,
                                             currency: currencies.selectedCurrency,
                                             rates: currencies.rates,
                                             excluded: OverlapDismissalStore.shared.dismissedKeys)
        )
    }

    /// The month a check-in read now is about: the one before this one.
    static func reportMonth(now: Date = Date(), calendar: Calendar = .billing) -> Date {
        // `--demo-checkin` (DEBUG; a release build reads no launch argument): this month, as the
        // notification on the 1st would have it, so a capture has history behind it and renewals to come.
        if LaunchFlag.value(of: "--demo-checkin") != nil { return now }
        return calendar.date(byAdding: .month, value: -1, to: now) ?? now
    }

    /// Last month's check-in, or nil when last month had no charges.
    static func lastMonth(now: Date = Date()) -> MonthlyCheckIn.Report? {
        let month = reportMonth(now: now)
        return MonthlyCheckIn.report(for: month, input: input(month: month), now: now)
    }

    /// The check-in Home points at: in the first seven days of the month, until it has been opened.
    /// `opened` is the month last opened (`openedKey`), which Home watches.
    static func forHome(opened: String, now: Date = Date(), calendar: Calendar = .billing) -> MonthlyCheckIn.Report? {
        // `--demo-checkin=home` (DEBUG; a release build reads no launch argument): any day is the first week.
        let firstWeek = MonthlyCheckIn.isFirstWeek(now, calendar: calendar) || LaunchFlag.value(of: "--demo-checkin") == "home"
        guard firstWeek, let report = lastMonth(now: now),
              opened != calendar.monthStamp(report.month) else { return nil }
        return report
    }

    static func markOpened(_ month: Date, calendar: Calendar = .billing) {
        UserDefaults.standard.set(calendar.monthStamp(month), forKey: openedKey)
    }

    /// The notification for the next 1st at 9:30, written from what is known now: what has been
    /// charged so far this month and what the schedule still has in it. Nil when that month has no charges.
    static func notice(now: Date = Date(), calendar: Calendar = .billing) -> (fireAt: Date, report: MonthlyCheckIn.Report)? {
        guard let fire = MonthlyCheckIn.noticeDate(after: now, calendar: calendar),
              let month = calendar.date(byAdding: .month, value: -1, to: fire),
              let report = MonthlyCheckIn.report(for: month, input: input(month: month), now: now, calendar: calendar) else { return nil }
        return (fire, report)
    }
}
