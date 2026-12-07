import XCTest
@testable import Pausely

/// A renewal reminder says the amount and the day, and ends with the question the person's own goal
/// asks (`OnboardingProfile.Goal`, chosen in setup or Settings). Trial reminders keep their words.
@MainActor
final class ReminderWordingTests: XCTestCase {

    private let cal = Calendar.billing

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private let netflix = Subscription(name: "Netflix", amount: 15.49, currency: "USD", billingFrequency: .monthly,
                                       nextBillingDate: nil, notifyBeforeDays: 3)
    private let icloud = Subscription(name: "iCloud+", amount: 2.99, currency: "USD", billingFrequency: .monthly,
                                      nextBillingDate: nil, notifyBeforeDays: 3)
    private let duolingo = Subscription(name: "Duolingo", amount: 59.99, currency: "USD", billingFrequency: .yearly,
                                        nextBillingDate: nil, notifyBeforeDays: 3)

    /// The amounts and the day as this iPhone writes them: "$15.49" in the US, "US$15.49" in Canada.
    private var n: String { MoneyFormat.string(Decimal(string: "15.49")!, "USD") }
    private var y: String { MoneyFormat.string(Decimal(string: "59.99")!, "USD") }
    private var c: String { MoneyFormat.string(Decimal(string: "2.99")!, "USD") }
    private var t: String { MoneyFormat.string(Decimal(string: "7.99")!, "USD") }
    private var dec3: String { DayText.date(day(2026, 12, 3), locale: L10n.locale, now: day(2026, 11, 30, hour: 9)) }

    /// The body of a reminder of `kind` about a charge on 3 December 2026.
    private func body(_ kind: ReminderPlanner.Kind, _ sub: Subscription, goal: OnboardingProfile.Goal?) -> String {
        let charge = day(2026, 12, 3)
        let daysBefore = kind == .renewalHeadsUp ? 3 : (kind == .renewalTomorrow || kind == .trialEnding ? 1 : (kind == .trialHeadsUp ? 2 : 0))
        let fire = cal.date(byAdding: .day, value: -daysBefore, to: day(2026, 12, 3, hour: 9))!
        let reminder = ReminderPlanner.Reminder(identifier: "test", kind: kind, subscriptionId: sub.id, fireDate: fire,
                                                eventDate: charge, daysBefore: daysBefore)
        return ReminderScheduler.content(for: reminder, subscription: sub, goal: goal).body
    }

    func testNoGoalAndTheTrialsGoalKeepTodaysWords() {
        for goal in [nil, OnboardingProfile.Goal.catchTrials] {
            XCTAssertEqual(body(.renewalHeadsUp, netflix, goal: goal), "\(n) on \(dec3). Keep it or cancel it?")
            XCTAssertEqual(body(.renewalTomorrow, netflix, goal: goal), "\(n) tomorrow. Cancel today if you don't want it to renew.")
            XCTAssertEqual(body(.renewalToday, netflix, goal: goal), "\(n) is due today.")
            XCTAssertEqual(body(.renewalHeadsUp, duolingo, goal: goal), "\(y) on \(dec3). Keep it or cancel it?")
        }
    }

    func testTheStoppedUsingGoalAsksWhetherItIsStillUsed() {
        XCTAssertEqual(body(.renewalHeadsUp, netflix, goal: .cutUnused), "\(n) on \(dec3). Do you still use it?")
        XCTAssertEqual(body(.renewalTomorrow, netflix, goal: .cutUnused), "\(n) tomorrow. Do you still use it? If not, cancel today.")
        XCTAssertEqual(body(.renewalToday, netflix, goal: .cutUnused), "\(n) is due today. Do you still use it?")
        XCTAssertEqual(body(.renewalHeadsUp, duolingo, goal: .cutUnused), "\(y) on \(dec3). Do you still use it?")
    }

    func testTheRotationGoalAsksWhetherItIsThisMonthsPick() {
        XCTAssertEqual(body(.renewalHeadsUp, netflix, goal: .rotateStreaming), "\(n) on \(dec3). Is it this month's pick?")
        XCTAssertEqual(body(.renewalTomorrow, netflix, goal: .rotateStreaming), "\(n) tomorrow. Is it this month's pick? If not, cancel today.")
        XCTAssertEqual(body(.renewalToday, netflix, goal: .rotateStreaming), "\(n) is due today. Is it this month's pick?")
    }

    /// Storage is not something anyone rotates: the rotation question would make no sense about it.
    func testTheRotationGoalLeavesWhatCannotRotateAsItWas() {
        XCTAssertEqual(body(.renewalHeadsUp, icloud, goal: .rotateStreaming), "\(c) on \(dec3). Keep it or cancel it?")
        XCTAssertEqual(body(.renewalHeadsUp, duolingo, goal: .rotateStreaming), "\(y) on \(dec3). Keep it or cancel it?")
    }

    func testTheAnnualBillsGoalSaysAYearlyChargeIsAWholeYear() {
        XCTAssertEqual(body(.renewalHeadsUp, duolingo, goal: .watchAnnualAndHikes), "\(y) for a whole year, on \(dec3). Keep it or cancel it?")
        XCTAssertEqual(body(.renewalTomorrow, duolingo, goal: .watchAnnualAndHikes), "\(y) for a whole year, tomorrow. Cancel today if you don't want it to renew.")
        XCTAssertEqual(body(.renewalToday, duolingo, goal: .watchAnnualAndHikes), "\(y) for a whole year is due today.")
        // A monthly plan's charge is not a year's.
        XCTAssertEqual(body(.renewalHeadsUp, netflix, goal: .watchAnnualAndHikes), "\(n) on \(dec3). Keep it or cancel it?")
    }

    func testTrialRemindersKeepTheirWordsWhateverTheGoal() {
        let trial = Subscription(name: "Disney+", amount: 7.99, currency: "USD", billingFrequency: .monthly,
                                 nextBillingDate: nil, notifyBeforeDays: 3, trialEndsAt: day(2026, 12, 3), status: .trial)
        for goal in [nil] + OnboardingProfile.Goal.allCases.map(Optional.some) {
            XCTAssertEqual(body(.trialHeadsUp, trial, goal: goal), "Cancel by tomorrow so you aren't charged \(t). Keep it or cancel it?")
            XCTAssertEqual(body(.trialEnding, trial, goal: goal), "After that it costs \(t) per month. Keep it or cancel it?")
        }
    }

    func testTheTitleIsTheSameWhateverTheGoal() {
        let charge = day(2026, 12, 3)
        let reminder = ReminderPlanner.Reminder(identifier: "t", kind: .renewalHeadsUp, subscriptionId: netflix.id,
                                                fireDate: day(2026, 11, 30, hour: 9), eventDate: charge, daysBefore: 3)
        for goal in [nil] + OnboardingProfile.Goal.allCases.map(Optional.some) {
            XCTAssertEqual(ReminderScheduler.content(for: reminder, subscription: netflix, goal: goal).title, "Netflix renews in 3 days")
        }
    }

    /// A goal is the person's only once they chose one: a profile never saved has a default nobody picked.
    func testAGoalCountsOnlyOnceChosen() throws {
        let suite = "ReminderWordingTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(OnboardingProfile.chosenGoal(defaults: defaults))
        var profile = OnboardingProfile()
        profile.goal = .rotateStreaming
        profile.save(defaults: defaults)
        XCTAssertEqual(OnboardingProfile.chosenGoal(defaults: defaults), .rotateStreaming)
    }

    /// Short enough to read whole on the Lock Screen, in every language: each renewal body, with a
    /// long amount and day put in, stays within 120 characters.
    func testEveryRenewalBodyFitsTheLockScreenInEveryLanguage() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Pausely/Localizable.xcstrings")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "source tree not available")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = json?["strings"] as? [String: [String: Any]] ?? [:]
        let keys = [
            "%@ on %@. Keep it or cancel it?", "%@ on %@. Do you still use it?", "%@ on %@. Is it this month's pick?",
            "%@ for a whole year, on %@. Keep it or cancel it?",
            "%@ tomorrow. Cancel today if you don't want it to renew.", "%@ tomorrow. Do you still use it? If not, cancel today.",
            "%@ tomorrow. Is it this month's pick? If not, cancel today.",
            "%@ for a whole year, tomorrow. Cancel today if you don't want it to renew.",
            "%@ is due today.", "%@ is due today. Do you still use it?", "%@ is due today. Is it this month's pick?",
            "%@ for a whole year is due today.",
        ]
        func filled(_ text: String) -> String {
            var out = text
            for placeholder in ["%1$@", "%2$@"] { out = out.replacingOccurrences(of: placeholder, with: "US$1,234.56") }
            return out.replacingOccurrences(of: "%@", with: "US$1,234.56")
        }
        for key in keys {
            let localizations = strings[key]?["localizations"] as? [String: Any] ?? [:]
            XCTAssertEqual(Set(localizations.keys), ["ar", "de", "es", "fr", "ja", "ko"], "\(key) is translated")
            XCTAssertLessThanOrEqual(filled(key).count, 120, key)
            for (language, entry) in localizations {
                let value = ((entry as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String ?? ""
                XCTAssertLessThanOrEqual(filled(value).count, 120, "\(language): \(value)")
            }
        }
    }
}
