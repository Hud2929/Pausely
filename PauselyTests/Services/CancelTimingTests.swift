import XCTest
@testable import Pausely

/// "Cancel before Mar 3 and you won't be charged" was said of services that ask for a month's notice
/// (found 2026-12-25, before 1.1.3 went out). The day to cancel by is counted back from the charge.
@MainActor
final class CancelTimingTests: XCTestCase {

    private let english = Locale(identifier: "en_US")
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func day(_ month: Int, _ day: Int, _ year: Int = 2026) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func help(_ notice: String?, access: String? = nil) throws -> CancelHelp {
        let more = (notice.map { #","notice":\#($0)"# } ?? "") + (access.map { #","access":"\#($0)""# } ?? "")
        let guide = try JSONDecoder().decode(CancelGuide.self, from: Data((#"{"name":"ADT","way":"phone","link":"https://help.adt.com/s","opens":"help","steps":[],"#
            + #""source":"https://help.adt.com/s","evidence":"page","checked":"2026-12-23"\#(more)}"#).utf8))
        return CancelHelp(kind: .guide, link: guide.link, guide: guide)
    }

    private func line(_ notice: String?, on now: Date, charge: Date, trial: Bool = false) throws -> CancelTiming.Line {
        try XCTUnwrap(CancelTiming.line(for: (charge, trial), help: try help(notice), now: now, calendar: utc, locale: english))
    }

    func testNoticeIsCountedBackFromTheCharge() throws {
        let thirty = #"{"count":30,"unit":"day"}"#
        XCTAssertEqual(try line(thirty, on: day(3, 1), charge: day(5, 10)),
                       .init(text: "Cancel by Apr 10. It renews on May 10 and asks for notice before that: 30 days.", isUrgent: false))
        XCTAssertEqual(try line(thirty, on: day(4, 10), charge: day(5, 10)),
                       .init(text: "Cancel by Apr 10. It renews on May 10 and asks for notice before that: 30 days.", isUrgent: true), "the last day")
        XCTAssertEqual(try line(thirty, on: day(4, 11), charge: day(5, 10)),
                       .init(text: "Cancel now. It asks for notice before it renews (30 days), so the charge on May 10 may still come.", isUrgent: true))
    }

    /// Three months before May 31 is the last day of February, not March 2.
    func testMonthsAreCalendarMonths() throws {
        XCTAssertEqual(try line(#"{"count":3,"unit":"month"}"#, on: day(1, 5), charge: day(5, 31)).text,
                       "Cancel by Feb 28. It renews on May 31 and asks for notice before that: 3 months.")
    }

    /// Late in the evening of May 9 is too late for a service that wants a day.
    func testADaysNoticeIsCountedToo() throws {
        XCTAssertEqual(try line(#"{"count":1,"unit":"day"}"#, on: day(5, 1), charge: day(5, 10)).text,
                       "Cancel by May 9. It renews on May 10 and asks for notice before that: 1 day.")
    }

    /// "You won't be charged" only where its page, or the store that bills, says it runs to the end of what is paid for.
    func testThePromiseIsMadeOnlyWhereItIsKnown() throws {
        let promise = "Cancel before May 10 and you won't be charged."
        let careful = "Cancel before May 10, when it next charges. If it asks for notice, its terms say how much."
        func said(_ help: CancelHelp) -> String? {
            CancelTiming.line(for: (day(5, 10), false), help: help, now: day(5, 1), calendar: utc, locale: english)?.text
        }
        XCTAssertEqual(said(try help(nil, access: "end")), promise)
        XCTAssertEqual(said(CancelHelp(kind: .googlePlay, link: CancelHelp.googlePlaySubscriptions)), promise)
        XCTAssertEqual(said(try help(nil)), careful)
        XCTAssertEqual(said(CancelHelp(kind: .search, link: nil)), careful)
    }

    /// The page gives the notice for a renewal, not for a trial, so nothing is promised either way.
    func testATrialWithNoticePromisesNothing() throws {
        XCTAssertEqual(try line(#"{"count":30,"unit":"day"}"#, on: day(5, 1), charge: day(5, 10), trial: true).text,
                       "Cancel as early as you can. Your free trial ends on May 10, and it asks for notice before it renews: 30 days.")
    }

    func testTheDayItselfAndApple() throws {
        XCTAssertEqual(try line(#"{"count":30,"unit":"day"}"#, on: day(5, 10), charge: day(5, 10)).isUrgent, true)
        let apple = CancelHelp(kind: .appleSubscription, link: CancelHelp.applesSubscriptions)
        XCTAssertEqual(CancelTiming.line(for: (day(5, 10), false), help: apple, now: day(5, 1), calendar: utc, locale: english)?.text,
                       "Apple needs at least 24 hours' notice before May 10 so it won't charge.")
    }

    /// Alo Moves closed: with nothing left to cancel there is no day to cancel by.
    func testNothingToCancelHasNoDay() throws {
        let help = CancelHelp.find(for: TestFactories.makeSubscription(name: "Alo Moves"))
        XCTAssertEqual(help.guide?.way, CancelGuide.Way.none)
        XCTAssertNil(CancelTiming.line(for: (day(5, 10), false), help: help, now: day(5, 1), calendar: utc, locale: english))
        XCTAssertNil(CancelTiming.line(for: (day(5, 10), false), help: help, now: day(5, 10), calendar: utc, locale: english))
    }

    /// The services themselves: a guide that asks for notice never comes with the promise.
    func testNoServiceThatAsksForNoticeIsPromisedNoCharge() {
        var checked = 0
        for guide in CancelGuideBook.shipped.guides {
            guard guide.notice != nil, guide.way != .none, !guide.isSoldOnlyInStores else { continue }
            checked += 1
            let help = CancelHelp.find(for: TestFactories.makeSubscription(name: guide.name))
            let text = CancelTiming.line(for: (day(12, 20), false), help: help, now: day(1, 2), calendar: utc, locale: english)?.text
            XCTAssertEqual(text?.contains("won't be charged"), false, guide.name)
        }
        XCTAssertGreaterThan(checked, 100)
    }
}
