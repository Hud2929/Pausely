import UserNotifications
import XCTest
@testable import Pausely

/// First-run setup asks iOS for notifications at the moment a lead time is chosen, and only when iOS
/// has never asked. "Not now" never asks; allowed or refused earlier, the step is as it was.
final class PermissionMomentTests: XCTestCase {

    private let everyStatus: [UNAuthorizationStatus] = [.notDetermined, .denied, .authorized, .provisional, .ephemeral]

    func testEachLeadTimeAsksWhenIOSHasNeverAsked() {
        for days in [7, 3, 1] {
            XCTAssertTrue(PermissionMoment.asksForNotifications(after: .lead(days: days), status: .notDetermined), "\(days) days")
        }
    }

    func testNothingIsAskedOnceIOSHasAnAnswer() {
        for status in everyStatus where status != .notDetermined {
            for days in [7, 3, 1] {
                XCTAssertFalse(PermissionMoment.asksForNotifications(after: .lead(days: days), status: status),
                               "\(days) days with status \(status.rawValue)")
            }
        }
    }

    func testNotNowNeverAsks() {
        for status in everyStatus {
            XCTAssertFalse(PermissionMoment.asksForNotifications(after: .notNow, status: status), "status \(status.rawValue)")
        }
    }

    /// Only the three lead times the step offers are a choice; anything else is not one.
    func testALeadTimeTheStepDoesNotOfferDoesNotAsk() {
        for days in [0, 2, 14, -1] {
            XCTAssertFalse(PermissionMoment.asksForNotifications(after: .lead(days: days), status: .notDetermined), "\(days) days")
        }
    }

    func testFirstSignUpAsksImmediatelyOnceWhenNeverAsked() {
        XCTAssertTrue(PermissionMoment.asksOnFirstSignUp(status: .notDetermined, alreadyPrompted: false))
        XCTAssertFalse(PermissionMoment.asksOnFirstSignUp(status: .notDetermined, alreadyPrompted: true))
        for status in everyStatus where status != .notDetermined {
            XCTAssertFalse(PermissionMoment.asksOnFirstSignUp(status: status, alreadyPrompted: false),
                           "status \(status.rawValue)")
        }
    }

    func testTheCaptionSaysItWillAskOnlyWhenItWill() {
        XCTAssertTrue(PermissionMoment.captionSaysItWillAsk(status: .notDetermined))
        for status in everyStatus where status != .notDetermined {
            XCTAssertFalse(PermissionMoment.captionSaysItWillAsk(status: status), "status \(status.rawValue)")
        }
    }
}
