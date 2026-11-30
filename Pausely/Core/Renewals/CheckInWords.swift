import Foundation

/// The words of a monthly check-in, on its slip and in its notification. Every figure in them comes
/// from `MonthlyCheckIn.Report`, formatted by `MoneyFormat`; nothing is said that the report does not hold.
enum CheckInWords {

    /// "November", in the app's language. A check-in's months are billing months, Gregorian whatever
    /// calendar the iPhone shows: an iPhone set to the Hijri calendar named 1 to 30 November after the
    /// Hijri month 1 November falls in, which holds half of it.
    static func month(_ date: Date, locale: Locale = L10n.locale) -> String {
        date.formatted(billingMonths(locale).month(.wide))
    }

    /// "Nov 2026", in billing months as above.
    static func monthYear(_ date: Date, locale: Locale = L10n.locale) -> String {
        date.formatted(billingMonths(locale).month(.abbreviated).year())
    }

    private static func billingMonths(_ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: .billing, timeZone: Calendar.billing.timeZone)
    }

    static func money(_ total: MonthlyCheckIn.Total) -> String {
        MoneyFormat.total(total.amount, total.currency, converted: total.converted)
    }

    private static func money(_ charge: MonthlyCheckIn.Charge) -> String {
        MoneyFormat.string(charge.amount, charge.currency)
    }

    /// "$84.97 across 6 charges"
    static func paidAcross(_ report: MonthlyCheckIn.Report) -> String {
        let paid = money(report.paid)
        return L10n.string("\(paid) across \(report.charges.count) charges")
    }

    // MARK: - The notification on the 1st

    /// "November: $84.97 across 6 charges"
    static func noticeTitle(_ report: MonthlyCheckIn.Report) -> String {
        let month = month(report.month), paid = money(report.paid)
        return L10n.string("\(month): \(paid) across \(report.charges.count) charges")
    }

    /// What changed, in at most two short sentences: against the month before, and a price that went
    /// up or a trial that became paid. With neither, what the check-in leads to.
    static func noticeBody(_ report: MonthlyCheckIn.Report) -> String {
        var parts: [String] = []
        if let change = changeLine(report) { parts.append(change) }
        switch report.finding {
        case .priceRose(let name, _, let to, let currency, _):
            parts.append(L10n.string("\(name) went up to \(MoneyFormat.string(to, currency))."))
        case .trialBecamePaid(let charge):
            parts.append(L10n.string("\(charge.name)'s free trial became paid."))
        default:
            break
        }
        if parts.isEmpty { parts.append(L10n.string("See what renews in \(month(report.nextMonth)).")) }
        return L10n.sentences(parts)
    }

    // MARK: - The slip

    /// "$12.00 more than October." Nil when the month before had no charges.
    static func changeLine(_ report: MonthlyCheckIn.Report) -> String? {
        guard let previous = report.previous, let change = report.change else { return nil }
        let before = month(report.previousMonth)
        let amount = MoneyFormat.total(abs(change), report.paid.currency, converted: report.paid.converted || previous.converted)
        if change > 0 { return L10n.string("\(amount) more than \(before).") }
        if change < 0 { return L10n.string("\(amount) less than \(before).") }
        return L10n.string("The same as \(before).")
    }

    static func notInTotal(_ count: Int) -> String {
        L10n.string("\(count) charges are in currencies without an exchange rate and aren't in this total.")
    }

    /// "Kept 1, cancelled 0. 2 renewals went through with no decision."
    static func decisions(_ report: MonthlyCheckIn.Report) -> String {
        var parts = [L10n.string("Kept \(report.kept), cancelled \(report.cancelled).")]
        if report.undecided > 0 { parts.append(L10n.string("\(report.undecided) renewals went through with no decision.")) }
        return L10n.sentences(parts)
    }

    static func finding(_ finding: MonthlyCheckIn.Finding, in report: MonthlyCheckIn.Report) -> String {
        switch finding {
        case .priceRose(let name, let from, let to, let currency, let on):
            return L10n.string("\(name) went up from \(MoneyFormat.string(from, currency)) to \(MoneyFormat.string(to, currency)) on \(L10n.day(on)).")
        case .trialBecamePaid(let charge):
            return L10n.string("\(charge.name)'s free trial became paid on \(L10n.day(charge.date)): \(money(charge)).")
        case .overlap(let kind, let names, let monthly):
            let list = names.formatted(.list(type: .and).locale(L10n.locale))
            return L10n.string("\(kind): \(list) at the same time, \(money(monthly)) a month.")
        case .noHoursLogged(let name, let amount, let currency, let frequency):
            return L10n.string("No hours logged for \(name) in \(month(report.month)). It costs \(frequency.priced(MoneyFormat.string(amount, currency))).")
        case .largestAhead(let charge):
            return L10n.string("Largest in the next 60 days: \(charge.name), \(money(charge)) on \(L10n.day(charge.date)).")
        }
    }

    /// What is still to come in the month after, with its largest charge.
    static func coming(_ report: MonthlyCheckIn.Report) -> String {
        let next = month(report.nextMonth)
        guard let largest = report.largestComing else { return L10n.string("Nothing more renews in \(next).") }
        if report.coming.count == 1 {
            return L10n.string("Still to come in \(next): \(largest.name), \(money(largest)) on \(L10n.day(largest.date)).")
        }
        return L10n.sentences([
            L10n.string("Still to come in \(next): \(report.coming.count) renewals, \(money(report.comingTotal))."),
            L10n.string("Largest: \(largest.name), \(money(largest)) on \(L10n.day(largest.date))."),
        ])
    }

    /// "14 decisions since Mar 2026: kept 9, cancelled 5"
    static func running(_ running: MonthlyCheckIn.Running) -> String {
        let since = monthYear(running.since)
        return running.decisions == 1
            ? L10n.string("1 decision since \(since): kept \(running.kept), cancelled \(running.cancelled)")
            : L10n.string("\(running.decisions) decisions since \(since): kept \(running.kept), cancelled \(running.cancelled)")
    }
}
