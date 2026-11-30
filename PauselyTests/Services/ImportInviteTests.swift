import XCTest
@testable import Pausely

/// When "Bring in the rest of your subscriptions" shows: after the setup questions, once, and not to
/// someone who already brought subscriptions in. And what it counts as added.
final class ImportInviteTests: XCTestCase {

    func testItFollowsTheQuestionsTheFirstTime() {
        XCTAssertTrue(ImportInvite.shows(questionsAnswered: true, alreadyShown: false, inboxesConnected: 0, importedDuringFirstRun: false))
    }

    func testNotBeforeTheQuestionsAreAnswered() {
        XCTAssertFalse(ImportInvite.shows(questionsAnswered: false, alreadyShown: false, inboxesConnected: 0, importedDuringFirstRun: false))
    }

    func testOnlyOnce() {
        XCTAssertFalse(ImportInvite.shows(questionsAnswered: true, alreadyShown: true, inboxesConnected: 0, importedDuringFirstRun: false))
    }

    func testNotForSomeoneWhoAlreadyImported() {
        XCTAssertFalse(ImportInvite.shows(questionsAnswered: true, alreadyShown: false, inboxesConnected: 1, importedDuringFirstRun: false),
                       "an inbox is already connected")
        XCTAssertFalse(ImportInvite.shows(questionsAnswered: true, alreadyShown: false, inboxesConnected: 0, importedDuringFirstRun: true),
                       "screenshots were read into the first run's slip")
    }

    func testWhatJoinedTheListIsCounted() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        XCTAssertEqual(ImportInvite.added(before: [a, b], now: [a, b]), 0)
        XCTAssertEqual(ImportInvite.added(before: [a, b], now: [a, b, c, d]), 2)
        XCTAssertEqual(ImportInvite.added(before: [a, b], now: [a, c]), 1, "one removed meanwhile does not lower the count")
    }
}
