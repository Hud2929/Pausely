import XCTest
@testable import Pausely

/// The optional lock on opening Pausely: off unless turned on, asks when the app opens and when it comes back
/// after more than 30 seconds away, lets the person in only once the iPhone has confirmed them, and never
/// locks someone out of an iPhone that has no passcode to ask with.
@MainActor
final class AppLockTests: XCTestCase {

    @MainActor
    final class FakeOwnerCheck: DeviceOwnerCheck {
        var kind: AppLock.Kind? = .faceID
        var answers: [Bool] = []
        private(set) var reasons: [String] = []
        func confirm(reason: String) async -> Bool {
            reasons.append(reason)
            return answers.isEmpty ? false : answers.removeFirst()
        }
    }

    private var defaults: UserDefaults!
    private var suite = ""
    private let start = ContinuousClock.now

    override func setUp() async throws {
        suite = "AppLockTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func lock(enabled: Bool, check: FakeOwnerCheck? = nil) -> AppLock {
        defaults.set(enabled, forKey: AppLock.enabledKey)
        return AppLock(check: check ?? FakeOwnerCheck(), defaults: defaults)
    }

    // MARK: When it asks

    func testTheRule() {
        let away = start
        XCTAssertFalse(AppLock.locks(enabled: false, available: true, firstOpening: true, backgroundedAt: nil, now: start))
        XCTAssertFalse(AppLock.locks(enabled: true, available: false, firstOpening: true, backgroundedAt: nil, now: start),
                       "an iPhone with no passcode has nothing to ask with")
        XCTAssertTrue(AppLock.locks(enabled: true, available: true, firstOpening: true, backgroundedAt: nil, now: start))
        XCTAssertFalse(AppLock.locks(enabled: true, available: true, firstOpening: false, backgroundedAt: away, now: away.advanced(by: .seconds(30))))
        XCTAssertTrue(AppLock.locks(enabled: true, available: true, firstOpening: false, backgroundedAt: away, now: away.advanced(by: .seconds(31))))
        XCTAssertFalse(AppLock.locks(enabled: true, available: true, firstOpening: false, backgroundedAt: nil, now: start),
                       "coming forward without having been away (a sheet, a prompt) does not ask")
        // A time away that comes out negative cannot be trusted. (The clock is the continuous one, which
        // changing the date in Settings does not move; with the wall clock, setting it back let anyone in.)
        XCTAssertTrue(AppLock.locks(enabled: true, available: true, firstOpening: false, backgroundedAt: away, now: away.advanced(by: .seconds(-3_600))))
    }

    func testOffNothingIsEverLocked() {
        let appLock = lock(enabled: false)
        appLock.comingForward(nil, now: start)
        appLock.wentAway(now: start)
        appLock.comingForward(nil, now: start.advanced(by: .seconds(3_600)))
        XCTAssertFalse(appLock.isLocked)
    }

    func testOnItAsksOnOpeningAndAgainOnlyAfterThirtySecondsAway() async {
        let check = FakeOwnerCheck()
        let appLock = lock(enabled: true, check: check)
        appLock.comingForward(nil, now: start)
        XCTAssertTrue(appLock.isLocked)

        check.answers = [true]
        await appLock.unlock()
        XCTAssertFalse(appLock.isLocked)
        XCTAssertEqual(check.reasons, [L10n.string("Unlock Pausely")])

        appLock.wentAway(now: start)
        appLock.comingForward(nil, now: start.advanced(by: .seconds(20)))
        XCTAssertFalse(appLock.isLocked, "a look at a message does not ask again")

        appLock.wentAway(now: start.advanced(by: .seconds(100)))
        appLock.comingForward(nil, now: start.advanced(by: .seconds(200)))
        XCTAssertTrue(appLock.isLocked)
    }

    func testARefusalOrCancelKeepsItLocked() async {
        let check = FakeOwnerCheck()
        check.answers = [false]
        let appLock = lock(enabled: true, check: check)
        appLock.comingForward(nil, now: start)
        await appLock.unlock()
        XCTAssertTrue(appLock.isLocked)
        XCTAssertEqual(check.reasons.count, 1)
    }

    func testThePromptComesUpByItselfOncePerLock() async {
        let check = FakeOwnerCheck()
        let appLock = lock(enabled: true, check: check)
        appLock.comingForward(nil, now: start)
        await appLock.offerOnce()   // dismissed
        await appLock.offerOnce()   // the app became active again after the prompt: it does not ask again by itself
        XCTAssertEqual(check.reasons.count, 1)
        XCTAssertTrue(appLock.isLocked)

        check.answers = [true]
        await appLock.unlock()      // the button
        XCTAssertFalse(appLock.isLocked)

        appLock.wentAway(now: start)
        appLock.comingForward(nil, now: start.advanced(by: .seconds(60)))
        check.answers = [true]
        await appLock.offerOnce()   // a new lock offers again
        XCTAssertEqual(check.reasons.count, 3)
        XCTAssertFalse(appLock.isLocked)
    }

    func testAnIPhoneWhosePasscodeWasRemovedLetsThePersonIn() async {
        let check = FakeOwnerCheck()
        let appLock = lock(enabled: true, check: check)
        appLock.comingForward(nil, now: start)
        XCTAssertTrue(appLock.isLocked)
        check.kind = nil
        await appLock.unlock()
        XCTAssertFalse(appLock.isLocked)
        XCTAssertTrue(check.reasons.isEmpty, "nothing was asked")
    }

    // MARK: The setting

    func testTurningItOnAsksFirstAndSavesOnlyWhenConfirmed() async {
        let check = FakeOwnerCheck()
        let appLock = lock(enabled: false, check: check)

        check.answers = [false]
        let refused = await appLock.setEnabled(true)
        XCTAssertFalse(refused)
        XCTAssertFalse(defaults.bool(forKey: AppLock.enabledKey))

        check.answers = [true]
        let confirmed = await appLock.setEnabled(true)
        XCTAssertTrue(confirmed)
        XCTAssertTrue(defaults.bool(forKey: AppLock.enabledKey))
        XCTAssertEqual(check.reasons, [L10n.string("Confirm it's you to lock Pausely"), L10n.string("Confirm it's you to lock Pausely")])
    }

    func testItCannotBeTurnedOnWithoutAPasscode() async {
        let check = FakeOwnerCheck()
        check.kind = nil
        let appLock = lock(enabled: false, check: check)
        let changed = await appLock.setEnabled(true)
        XCTAssertFalse(changed)
        XCTAssertFalse(defaults.bool(forKey: AppLock.enabledKey))
        XCTAssertTrue(check.reasons.isEmpty)
    }

    func testTurningItOffDoesNotAsk() async {
        let check = FakeOwnerCheck()
        let appLock = lock(enabled: true, check: check)
        let changed = await appLock.setEnabled(false)
        XCTAssertTrue(changed)
        XCTAssertFalse(defaults.bool(forKey: AppLock.enabledKey))
        XCTAssertTrue(check.reasons.isEmpty)
    }

    func testTheWayInIsNamedAsTheIPhoneNamesIt() {
        XCTAssertEqual(AppLock.Kind.faceID.name, "Face ID")
        XCTAssertEqual(AppLock.Kind.touchID.name, "Touch ID")
        XCTAssertEqual(AppLock.Kind.opticID.name, "Optic ID")
        XCTAssertEqual(AppLock.Kind.passcode.name, L10n.string("your passcode"))
    }

    /// Face ID refuses an app whose Info.plist does not say why it asks: the lock would never open.
    func testInfoPlistSaysWhyFaceIDIsUsed() throws {
        let text = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSFaceIDUsageDescription") as? String)
        XCTAssertTrue(text.contains("Face ID"))
    }
}
