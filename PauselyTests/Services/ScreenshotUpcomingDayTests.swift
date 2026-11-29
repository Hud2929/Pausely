import CoreGraphics
import XCTest
@testable import Pausely

/// A4 (2026-11-29): a list of renewals still to come ("Upcoming") heads its rows with "Today", "Tomorrow" and weekday names.
/// Each is read against `now`: a weekday there is the next such day, today included, in each of the app's six languages.
/// Outside such a list a weekday is still the last such day before today, as a feed of charges heads this week's rows.
final class ScreenshotUpcomingDayTests: XCTestCase {

    private typealias Item = ScreenshotParser.DetectedItem

    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// Monday 23 November 2026.
    private var now: Date { day(2026, 11, 23) }

    private struct Words {
        let heading: String, today: String, tomorrow: String, friday: String, monday: String
        var rightToLeft = false
    }

    private let languages: [String: Words] = [
        "en": Words(heading: "Upcoming", today: "Today", tomorrow: "Tomorrow", friday: "Friday", monday: "Monday"),
        "de": Words(heading: "Anstehend", today: "Heute", tomorrow: "Morgen", friday: "Freitag", monday: "Montag"),
        "fr": Words(heading: "À venir", today: "Aujourd'hui", tomorrow: "Demain", friday: "Vendredi", monday: "Lundi"),
        "es": Words(heading: "Próximos", today: "Hoy", tomorrow: "Mañana", friday: "Viernes", monday: "Lunes"),
        "ja": Words(heading: "予定", today: "今日", tomorrow: "明日", friday: "金曜日", monday: "月曜日"),
        "ar": Words(heading: "القادمة", today: "اليوم", tomorrow: "غدًا", friday: "الجمعة", monday: "الاثنين", rightToLeft: true),
    ]

    /// A line of words at the reading side of the page: the left, or the right in Arabic.
    private func words(_ text: String, y: CGFloat, size: CGFloat, rightToLeft: Bool, bold: Bool = false, muted: Bool = false) -> StatementInk {
        StatementInk(text, y: y, size: size, right: rightToLeft, muted: muted, bold: bold)
    }

    private func row(_ name: String, _ amount: String, y: CGFloat, rightToLeft: Bool) -> [StatementInk] {
        [words(name, y: y, size: 30, rightToLeft: rightToLeft, bold: true), StatementInk(amount, y: y, size: 30, right: !rightToLeft)]
    }

    /// The heading (when `heading`), then four days, each over one row: today, tomorrow, Friday and Monday. Without the
    /// heading the days go newest first, as a feed of charges lists them (in any other order a feed's days are not taken).
    private func page(_ w: Words, heading: Bool = true) -> StatementShot {
        var inks = heading ? [words(w.heading, y: 160, size: 30, rightToLeft: w.rightToLeft, bold: true)] : []
        let today = (w.today, "Netflix", "$15.49"), tomorrow = (w.tomorrow, "Spotify", "$11.99")
        let days = (heading ? [today, tomorrow] : [tomorrow, today]) + [(w.friday, "Dropbox", "$9.99"), (w.monday, "Hulu", "$17.99")]
        for (index, (label, name, amount)) in days.enumerated() {
            let top = 240 + CGFloat(index) * 150
            inks.append(words(label, y: top, size: 26, rightToLeft: w.rightToLeft, muted: true))
            inks += row(name, amount, y: top + 56, rightToLeft: w.rightToLeft)
        }
        return StatementShot(inks: inks)
    }

    private func parse(_ shot: StatementShot) -> [Item] {
        ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: "USD", now: now, calendar: calendar)
    }

    private func check(_ language: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let w = languages[language] else { return XCTFail("no words for \(language)", file: file, line: line) }
        let items = parse(page(w))
        let found = StatementCorpus.describe(items, calendar: calendar)
        let expected: [(String, Date)] = [("Netflix", day(2026, 11, 23)), ("Spotify", day(2026, 11, 24)),
                                          ("Dropbox", day(2026, 11, 27)), ("Hulu", day(2026, 11, 23))]
        XCTAssertEqual(items.count, 4, "\(language): \(found)", file: file, line: line)
        for (name, date) in expected {
            let item = items.first { $0.name == name }
            XCTAssertEqual(item?.renewalDate, date, "\(language) \(name): \(found)", file: file, line: line)
            XCTAssertEqual(item?.seenOn, [], "\(language) \(name) is to come, never seen: \(found)", file: file, line: line)
        }
    }

    func testEnglishUpcomingDays() { check("en") }
    func testGermanUpcomingDays() { check("de") }
    func testFrenchUpcomingDays() { check("fr") }
    func testSpanishUpcomingDays() { check("es") }
    func testJapaneseUpcomingDays() { check("ja") }
    func testArabicUpcomingDays() { check("ar") }

    /// The words alone, as the day reader takes them: "Tomorrow" is a day ahead wherever it stands, and a weekday is the next
    /// such day only in a list of renewals to come.
    func testEachWordIsReadAgainstNow() {
        for (language, w) in languages {
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.today, now: now, calendar: calendar, ahead: true), day(2026, 11, 23), language)
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.tomorrow, now: now, calendar: calendar, ahead: true), day(2026, 11, 24), language)
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.tomorrow, now: now, calendar: calendar), day(2026, 11, 24), language)
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.friday, now: now, calendar: calendar, ahead: true), day(2026, 11, 27), language)
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.monday, now: now, calendar: calendar, ahead: true), day(2026, 11, 23),
                           "\(language): today's weekday is today")
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.friday, now: now, calendar: calendar), day(2026, 11, 20), language)
            XCTAssertEqual(ScreenshotParser.dayOnlyLine(w.monday, now: now, calendar: calendar), day(2026, 11, 16), language)
        }
        // A word that holds "tomorrow" is not it: the day after tomorrow, and German's morning greeting.
        for words in ["Übermorgen", "Guten Morgen", "Après-demain", "Pasado mañana"] {
            XCTAssertNil(ScreenshotParser.dayOnlyLine(words, now: now, calendar: calendar, ahead: true), words)
        }
    }

    /// Without the heading the same page is a feed of charges: a weekday is the one gone by, and tomorrow is never a charge seen.
    func testWithoutTheHeadingAWeekdayIsTheOneGoneBy() {
        let items = parse(page(languages["en"]!, heading: false))
        let found = StatementCorpus.describe(items, calendar: calendar)
        XCTAssertEqual(items.first { $0.name == "Dropbox" }?.renewalDate, day(2026, 11, 20), found)
        XCTAssertEqual(items.first { $0.name == "Hulu" }?.renewalDate, day(2026, 11, 16), found)
        XCTAssertEqual(items.first { $0.name == "Netflix" }?.seenOn, [day(2026, 11, 23)], found)
        XCTAssertEqual(items.first { $0.name == "Spotify" }?.renewalDate, day(2026, 11, 24), found)
        XCTAssertEqual(items.first { $0.name == "Spotify" }?.seenOn, [], "tomorrow is not a charge seen: \(found)")
    }

    /// Under a row in a list to come, "Tomorrow · Monthly" is its day and how often.
    func testTomorrowUnderARowIsItsDay() {
        let inks = [StatementInk("Upcoming", y: 160, size: 30, bold: true)]
            + row("Adobe", "$59.99", y: 240, rightToLeft: false) + [StatementInk("Tomorrow · Monthly", y: 286, size: 26, muted: true)]
            + row("Dropbox", "$11.99", y: 380, rightToLeft: false) + [StatementInk("Friday · Monthly", y: 426, size: 26, muted: true)]
        let items = parse(StatementShot(inks: inks))
        let found = StatementCorpus.describe(items, calendar: calendar)
        let adobe = items.first { $0.amount == Decimal(string: "59.99") }
        XCTAssertEqual(adobe?.renewalDate, day(2026, 11, 24), found)
        XCTAssertEqual(adobe?.frequency, .monthly, found)
        XCTAssertEqual(items.first { $0.name == "Dropbox" }?.renewalDate, day(2026, 11, 27), found)
    }
}
