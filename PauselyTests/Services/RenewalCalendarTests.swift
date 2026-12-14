import XCTest
@testable import Pausely

/// The calendar file of renewals: the days the app shows, each subscription's own reminder, trial ends, nothing
/// for what no longer renews, and a file no name can break.
@MainActor
final class RenewalCalendarTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    /// The file's lines with folding undone.
    private func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n ", with: "").components(separatedBy: "\r\n").filter { !$0.isEmpty }
    }

    func testMonthEndRenewalsFallOnTheDaysTheAppShowsForTheNextYear() {
        let gym = Subscription(name: "Gym", amount: 40, currency: "USD", billingFrequency: .monthly,
                               nextBillingDate: day(2026, 1, 31), notifyBeforeDays: 3)
        let text = RenewalCalendar.ics(for: [gym], now: day(2027, 1, 15), calendar: calendar)
        let starts = lines(text).filter { $0.hasPrefix("DTSTART;VALUE=DATE:") }.map { String($0.suffix(8)) }
        XCTAssertEqual(starts, ["20270131", "20270228", "20270331", "20270430", "20270531", "20270630",
                                "20270731", "20270831", "20270930", "20271031", "20271130", "20271231"])
        XCTAssertTrue(lines(text).contains("DTEND;VALUE=DATE:20270301"), "an all-day event ends the next day")
        XCTAssertEqual(lines(text).filter { $0 == "TRIGGER:-P2DT15H" }.count, 12, "9:00, three days before each")
        let summary = "SUMMARY:" + RenewalCalendar.escaped(L10n.string("Gym renews · \(MoneyFormat.string(40, "USD"))"))
        XCTAssertEqual(lines(text).filter { $0 == summary }.count, 12)
    }

    func testATrialsLastDayIsItsOwnEventAndWhatNoLongerRenewsIsLeftOut() {
        let trial = Subscription(name: "Max", amount: 9.99, currency: "USD", billingFrequency: .monthly,
                                 nextBillingDate: day(2027, 2, 10), notifyBeforeDays: 0, trialEndsAt: day(2027, 2, 10), status: .trial)
        let gone = Subscription(name: "DAZN", amount: 20, currency: "EUR", billingFrequency: .monthly,
                                nextBillingDate: day(2027, 2, 1), status: .cancelled)
        let all = lines(RenewalCalendar.ics(for: [trial, gone], now: day(2027, 1, 15), calendar: calendar))
        let uids = all.filter { $0.hasPrefix("UID:") }
        let id = trial.id.uuidString.lowercased()
        XCTAssertEqual(uids.first, "UID:\(id)-trial-20270210@pausely.pro")
        XCTAssertFalse(uids.contains("UID:\(id)-20270210@pausely.pro"), "the trial's event covers its first charge")
        XCTAssertTrue(uids.contains("UID:\(id)-20270310@pausely.pro"), "the charges after it are there")
        XCTAssertTrue(all.contains("SUMMARY:" + RenewalCalendar.escaped(L10n.string("Max: free trial ends"))))
        XCTAssertFalse(all.contains { $0.contains("DAZN") }, "a cancelled subscription has no renewals")
        // The trial alerts as the app does, two days and one day before at 10:00, whatever the renewal
        // setting; with "Remind me: Off", its renewals alert nothing.
        XCTAssertEqual(all.filter { $0 == "BEGIN:VALARM" }.count, 2)
        XCTAssertEqual(all.filter { $0.hasPrefix("TRIGGER:") }, ["TRIGGER:-P1DT14H", "TRIGGER:-PT14H"])
    }

    func testEachEventKeepsItsIdSoANewerFileUpdatesInsteadOfDoubling() {
        let sub = Subscription(name: "Netflix", amount: 15.49, currency: "USD", billingFrequency: .monthly, nextBillingDate: day(2027, 1, 20))
        let morning = RenewalCalendar.ics(for: [sub], now: day(2027, 1, 15).addingTimeInterval(-3 * 3600), calendar: calendar)
        let evening = RenewalCalendar.ics(for: [sub], now: day(2027, 1, 15).addingTimeInterval(6 * 3600), calendar: calendar)
        XCTAssertEqual(lines(morning).filter { $0.hasPrefix("UID:") }, lines(evening).filter { $0.hasPrefix("UID:") })
        XCTAssertEqual(lines(morning).filter { $0.hasPrefix("UID:") }.count, 12)
    }

    func testANameCannotAddLinesToTheFile() throws {
        let hostile = Subscription(name: "Evil\r\nEND:VEVENT\r\nBEGIN:VEVENT\nSUMMARY:x, y; z \\\u{0007}", amount: 1, currency: "USD",
                                   billingFrequency: .yearly, nextBillingDate: day(2027, 3, 1))
        let all = lines(RenewalCalendar.ics(for: [hostile], now: day(2027, 1, 15), calendar: calendar))
        XCTAssertEqual(all.filter { $0 == "BEGIN:VEVENT" }.count, 1)
        XCTAssertEqual(all.filter { $0 == "END:VEVENT" }.count, 1)
        let summary = try XCTUnwrap(all.first { $0.hasPrefix("SUMMARY:") })
        XCTAssertTrue(summary.hasPrefix("SUMMARY:Evil\\nEND:VEVENT\\nBEGIN:VEVENT\\nSUMMARY:x\\, y\\; z \\\\ "), summary)
        XCTAssertFalse(summary.unicodeScalars.contains("\u{0007}"), "control characters are dropped")
    }

    func testLongLinesAreFoldedAt75BytesWithoutSplittingACharacter() {
        let name = String(repeating: "サブスクリプション", count: 6)
        let sub = Subscription(name: name, amount: 1200, currency: "JPY", billingFrequency: .yearly, nextBillingDate: day(2027, 3, 1))
        let text = RenewalCalendar.ics(for: [sub], now: day(2027, 1, 15), calendar: calendar)
        for raw in text.components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(raw.utf8.count, 75, raw)
        }
        XCTAssertTrue(lines(text).contains { $0.hasPrefix("SUMMARY:") && $0.contains(name) }, "unfolded, the name is whole")
        XCTAssertTrue(text.hasSuffix("END:VCALENDAR\r\n"))
    }
}
