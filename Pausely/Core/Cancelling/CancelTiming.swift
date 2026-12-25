import Foundation

/// When to cancel by, in one sentence, for the verdict and the subscription's own screen.
///
/// "Cancel before Mar 3 and you won't be charged" is a promise, and it is false for a service that asks for
/// notice: ADT wants 30 days, and someone who cancelled on Mar 1 was charged on Mar 3. So the notice its
/// guide gives is counted back from the charge.
enum CancelTiming {
    struct Line: Equatable {
        let text: String
        /// Said in the colour of money about to go.
        let isUrgent: Bool
    }

    @MainActor
    static func line(for charge: (date: Date, isTrialEnd: Bool), help: CancelHelp, now: Date = Date(),
                     calendar: Calendar = .billing, locale: Locale = L10n.locale) -> Line? {
        // Nothing charges again by itself, so there is no day to cancel by: its steps say so.
        if help.kind == .guide, help.guide?.way == CancelGuide.Way.none { return nil }
        let day = DayText.date(charge.date, locale: locale, now: now)
        if calendar.calendarDays(from: now, to: charge.date) <= 0 {
            return Line(text: charge.isTrialEnd
                        ? L10n.string("Your free trial ends today — cancel right away if you don't want to be charged.")
                        : L10n.string("Today is the renewal day — cancel right away if it hasn't charged yet."), isUrgent: true)
        }
        if help.kind == .appleSubscription {
            return Line(text: L10n.string("Apple needs at least 24 hours' notice before \(day) so it won't charge."), isUrgent: false)
        }
        guard let notice = help.guide?.notice,
              let deadline = calendar.date(byAdding: notice.unit == .month ? .month : .day, value: -notice.count, to: charge.date) else {
            // Promised only for a store, or where the service's own page says what happens on cancelling.
            let isKnown = help.kind != .search && (help.guide == nil || help.guide?.worksToTheEnd != nil)
            return Line(text: isKnown ? L10n.string("Cancel before \(day) and you won't be charged.")
                                      : L10n.string("Cancel before \(day), when it next charges. If it asks for notice, its terms say how much."), isUrgent: false)
        }
        let length = CancelGuide.length(notice, locale: locale)
        // Its page gives the notice for a renewal. Whether a free trial needs it too, it doesn't say.
        if charge.isTrialEnd {
            return Line(text: L10n.string("Cancel as early as you can. Your free trial ends on \(day), and it asks for notice before it renews: \(length)."), isUrgent: false)
        }
        let daysLeft = calendar.calendarDays(from: now, to: deadline)
        if daysLeft < 0 {
            return Line(text: L10n.string("Cancel now. It asks for notice before it renews (\(length)), so the charge on \(day) may still come."), isUrgent: true)
        }
        return Line(text: L10n.string("Cancel by \(DayText.date(deadline, locale: locale, now: now)). It renews on \(day) and asks for notice before that: \(length)."), isUrgent: daysLeft == 0)
    }
}
