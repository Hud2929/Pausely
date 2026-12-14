import Foundation

/// The renewals as a calendar file (iCalendar, RFC 5545), for Calendar, Google Calendar or Outlook: no
/// calendar permission is asked, and the file goes only where the person sends it from the share sheet.
///
/// Each renewal in the next year is an all-day event on the day the app itself shows (`RenewalSchedule`:
/// a plan begun on the 31st renews on the last day of a short month, which a repeating rule would skip), with
/// the subscription's own reminder as an alert at 9:00, that many days before. A free trial's last day is an
/// event of its own. Each event's id is the subscription and the day, so importing a newer file updates the
/// events instead of doubling them. Names can come from scanned email: line breaks and the characters the
/// format reserves are escaped, so a name cannot add lines of its own to the file.
enum RenewalCalendar {
    static let horizonDays = 366

    static func ics(for subscriptions: [Subscription], now: Date = Date(), calendar: Calendar = .billing) -> String {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: horizonDays, to: today) ?? today
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Pausely//Renewals//EN", "CALSCALE:GREGORIAN",
                     "METHOD:PUBLISH", "X-WR-CALNAME:" + escaped(L10n.string("Pausely renewals"))]
        let stamp = utcStamp(now)

        for sub in subscriptions where sub.renewsAutomatically {
            let price = MoneyFormat.string(sub.amount, sub.currency)
            let trialEnd = sub.status == .trial ? sub.trialEndsAt.map { calendar.startOfDay(for: $0) } : nil
            if let trialEnd, trialEnd >= today {
                // The app's own trial reminders: two days and one day before, at 10:00 (ReminderPlanner),
                // whatever the renewal setting says.
                lines += event(uid: "\(sub.id.uuidString.lowercased())-trial-\(day(trialEnd, calendar))", stamp: stamp,
                               day: trialEnd, calendar: calendar,
                               summary: L10n.string("\(sub.name): free trial ends"), triggers: trialTriggers)
            }
            guard let anchor = sub.nextBillingDate else { continue }
            let renewals = RenewalSchedule.upcomingRenewals(anchor: anchor, frequency: sub.billingFrequency,
                                                            onOrAfter: today, count: 60, calendar: calendar)
            for renewal in renewals where calendar.startOfDay(for: renewal) <= end {
                // As the reminders do: nothing is charged during a trial, and the trial's own event covers a
                // first charge on the day after it ends.
                if let trialEnd, calendar.calendarDays(from: trialEnd, to: renewal) <= 1 { continue }
                lines += event(uid: "\(sub.id.uuidString.lowercased())-\(day(renewal, calendar))", stamp: stamp,
                               day: renewal, calendar: calendar,
                               summary: L10n.string("\(sub.name) renews · \(price)"), triggers: renewalTriggers(sub.notifyBeforeDays))
            }
        }
        lines.append("END:VCALENDAR")
        return lines.flatMap(folded).joined(separator: "\r\n") + "\r\n"
    }

    /// Alarms count back from the start of the event's day. A trial: 10:00 two days before, and 10:00 the day before.
    static let trialTriggers = ["-P1DT14H", "-PT14H"]

    /// A renewal: 9:00, the subscription's own number of days before; none when its reminder is off.
    static func renewalTriggers(_ daysBefore: Int) -> [String] {
        daysBefore > 0 ? ["-P\(daysBefore - 1)DT15H"] : []
    }

    private static func event(uid: String, stamp: String, day date: Date, calendar: Calendar,
                              summary: String, triggers: [String]) -> [String] {
        let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        var lines = ["BEGIN:VEVENT", "UID:\(uid)@pausely.pro", "DTSTAMP:\(stamp)",
                     "DTSTART;VALUE=DATE:\(day(date, calendar))", "DTEND;VALUE=DATE:\(day(next, calendar))",
                     "SUMMARY:" + escaped(summary), "TRANSP:TRANSPARENT"]
        for trigger in triggers {
            lines += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:" + escaped(summary),
                      "TRIGGER:\(trigger)", "END:VALARM"]
        }
        lines.append("END:VEVENT")
        return lines
    }

    /// A day as the format writes it: 20261231.
    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func utcStamp(_ date: Date) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let p = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", p.year ?? 0, p.month ?? 0, p.day ?? 0,
                      p.hour ?? 0, p.minute ?? 0, p.second ?? 0)
    }

    /// Text as the format requires: backslash, semicolon and comma escaped, a line break written as \n, and
    /// any other control character dropped.
    static func escaped(_ text: String) -> String {
        var out = ""
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case ";": out += "\\;"
            case ",": out += "\\,"
            case "\n", "\r", "\u{2028}", "\u{2029}": out += "\\n"
            default:
                if scalar.properties.generalCategory == .control { continue }
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Lines longer than 75 bytes are folded: the rest goes on following lines that begin with a space, never
    /// splitting a character.
    static func folded(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var bytes = 0
        for character in line {
            let size = String(character).utf8.count
            let limit = result.isEmpty ? 75 : 74
            if bytes + size > limit {
                result.append(result.isEmpty ? current : " " + current)
                current = ""
                bytes = 0
            }
            current.append(character)
            bytes += size
        }
        result.append(result.isEmpty ? current : " " + current)
        return result
    }
}
