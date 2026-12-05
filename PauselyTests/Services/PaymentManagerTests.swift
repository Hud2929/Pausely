import XCTest
@testable import Pausely

/// What Pro unlocks, and the free tier's limit.
final class PaymentManagerTests: XCTestCase {

    private var originalCurrency: String = "USD"

    override func setUp() {
        super.setUp()
        originalCurrency = CurrencyManager.shared.selectedCurrency
        CurrencyManager.shared.selectedCurrency = "USD"
    }

    override func tearDown() {
        CurrencyManager.shared.selectedCurrency = originalCurrency
        super.tearDown()
    }

    // Pro prices on screen come only from StoreKit (`Product.displayPrice`); see
    // `CurrencyGuardTests` for the rule that Pausely never shows a price it worked out itself.

    // MARK: - Entitlements

    /// What Pro unlocks, and so what the paywall lists and the store page may promise: tracking more
    /// than the free plan does, and Pause Plan. A third thing listed here has to exist.
    func testProUnlocksExactlyWhatExists() {
        XCTAssertEqual(ProFeature.allCases, [.unlimitedSubscriptions, .pausePlan, .spendForecast, .batchScreenshotImport, .cancelConcierge])
        XCTAssertEqual(ProFeature.allCases.map(\.title), [
            "Unlimited subscriptions",
            "Pause Plan: rotate your streaming",
            "12-month forecast & cut simulator",
            "Unlimited screenshot imports (up to 10 at once)",
            "Cancel & refund email drafts",
        ])
    }

    func testFreeTier_locksProFeaturesAndStopsAtTheLimit() {
        let limit = FreeTier.subscriptionLimit
        XCTAssertTrue(ProFeature.canAddSubscription(currentCount: limit - 1, isPro: false))
        XCTAssertFalse(ProFeature.canAddSubscription(currentCount: limit, isPro: false))
        XCTAssertEqual(FreeTier.screenshotImportLimit, 1)
        XCTAssertTrue(ProFeature.canUseScreenshotImport(usedCount: 0, isPro: false))
        XCTAssertFalse(ProFeature.canUseScreenshotImport(usedCount: FreeTier.screenshotImportLimit, isPro: false))
        XCTAssertEqual(FreeTier.screenshotImportsRemaining(isPro: false, used: 0), 1)
        XCTAssertEqual(FreeTier.screenshotImportsRemaining(isPro: false, used: 1), 0)
        XCTAssertEqual(FreeTier.screenshotImportsRemaining(isPro: false, used: 4), 0)
        for feature in ProFeature.allCases {
            XCTAssertFalse(feature.isUnlocked(isPro: false), "\(feature) should be locked on the free tier")
        }
    }

    func testPro_unlocksEveryFeatureAndHasNoLimit() {
        XCTAssertTrue(ProFeature.canAddSubscription(currentCount: 500, isPro: true))
        XCTAssertTrue(ProFeature.canUseScreenshotImport(usedCount: 500, isPro: true))
        XCTAssertNil(FreeTier.screenshotImportsRemaining(isPro: true, used: 500))
        for feature in ProFeature.allCases {
            XCTAssertTrue(feature.isUnlocked(isPro: true), "\(feature) should be unlocked for Pro")
        }
    }

    func testFreeScreenshotImportCounterPersistsAndResetsCleanly() throws {
        let suite = "PaymentManagerTests.screenshotAllowance"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(FreeTier.screenshotImportsUsed(defaults: defaults), 0)
        XCTAssertTrue(ProFeature.canUseScreenshotImport(usedCount: FreeTier.screenshotImportsUsed(defaults: defaults), isPro: false))

        FreeTier.recordScreenshotImportUse(defaults: defaults)
        XCTAssertEqual(FreeTier.screenshotImportsUsed(defaults: defaults), 1)
        XCTAssertFalse(ProFeature.canUseScreenshotImport(usedCount: FreeTier.screenshotImportsUsed(defaults: defaults), isPro: false))
        XCTAssertTrue(ProFeature.canUseScreenshotImport(usedCount: FreeTier.screenshotImportsUsed(defaults: defaults), isPro: true))

        FreeTier.resetScreenshotImportsUsed(defaults: defaults)
        XCTAssertEqual(FreeTier.screenshotImportsUsed(defaults: defaults), 0)
    }

    @MainActor
    func testPaymentManager_usesTheSameRule() {
        let payments = PaymentManager.shared
        for feature in ProFeature.allCases {
            XCTAssertEqual(payments.isUnlocked(feature), feature.isUnlocked(isPro: payments.isPremium))
        }
        let full = (0..<FreeTier.subscriptionLimit).map { TestFactories.makeSubscription(name: "Charging \($0)") }
        XCTAssertEqual(payments.hasRoom(in: full),
                       ProFeature.canAddSubscription(currentCount: FreeTier.subscriptionLimit, isPro: payments.isPremium))
    }

    // MARK: - Pausely's own line in the list

    private func own(_ tier: SubscriptionTier, price: String, currency: String, trial: Bool = false) -> StoreKitManager.OwnSubscription {
        StoreKitManager.OwnSubscription(tier: tier, price: Decimal(string: price)!, currency: currency,
                                        renews: Date(timeIntervalSince1970: 1_800_000_000), isTrial: trial)
    }

    /// Profile says when the plan renews, when a free trial ends, or (renewal switched off) when it ends.
    func testThePlanSaysWhenItRenewsOrEnds() {
        let english = Locale(identifier: "en_US")
        var plan = own(.proAnnual, price: "29.99", currency: "USD")
        let day = Date(timeIntervalSince1970: 1_800_000_000).formatted(.dateTime.month(.abbreviated).day().year().locale(english))
        XCTAssertEqual(plan.statusLine(locale: english), "Renews \(day)")

        plan.willRenew = false
        XCTAssertEqual(plan.statusLine(locale: english), "Ends \(day)")

        let trial = own(.proAnnual, price: "29.99", currency: "USD", trial: true)
        XCTAssertEqual(trial.statusLine(locale: english), "Free trial ends \(day)")

        let undated = StoreKitManager.OwnSubscription(tier: .pro, price: 4.99, currency: "USD", renews: nil, isTrial: false)
        XCTAssertNil(undated.statusLine(locale: english))
        XCTAssertFalse(undated.hasBillingProblem)
        XCTAssertNil(undated.transactionId)
    }

    /// The line is what the App Store states for this customer. It used to be able to go in at US
    /// launch prices, as "USD", with a next charge that was only a guess.
    @MainActor
    func testPauselysOwnLineIsExactlyWhatTheAppStoreStates() {
        let line = PaymentManager.pauselyLine(own(.proAnnual, price: "39.99", currency: "CAD"))
        XCTAssertEqual(line.name, "Pausely Pro")
        XCTAssertEqual(line.amount, Decimal(string: "39.99"))
        XCTAssertEqual(line.currency, "CAD")
        XCTAssertEqual(line.billingFrequency, .yearly)
        XCTAssertEqual(line.nextBillingDate, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(line.status, .active)
        XCTAssertNil(line.trialEndsAt)
        XCTAssertTrue(line.isPausely)
    }

    @MainActor
    func testDuringTheFreeTrialTheLineIsATrialEndingOnTheFirstCharge() {
        let line = PaymentManager.pauselyLine(own(.pro, price: "4.99", currency: "USD", trial: true))
        XCTAssertEqual(line.status, .trial)
        XCTAssertEqual(line.trialEndsAt, line.nextBillingDate)
        XCTAssertEqual(line.billingFrequency, .monthly)
    }

    /// A line an earlier version added at US prices is brought to the App Store's; a right one is left alone.
    @MainActor
    func testAWronglyPricedLineIsCorrectedAndARightOneIsNotTouched() throws {
        let stated = own(.proAnnual, price: "39.99", currency: "CAD")
        var wrong = PaymentManager.pauselyLine(own(.proAnnual, price: "29.99", currency: "USD"))
        wrong.notifyBeforeDays = 7
        let fixed = try XCTUnwrap(PaymentManager.corrected(wrong, to: stated))
        XCTAssertEqual(fixed.amount, Decimal(string: "39.99"))
        XCTAssertEqual(fixed.currency, "CAD")
        XCTAssertEqual(fixed.id, wrong.id)
        XCTAssertEqual(fixed.notifyBeforeDays, 7, "what the person set stays")
        XCTAssertEqual(fixed.nextBillingDate, wrong.nextBillingDate)
        XCTAssertNil(PaymentManager.corrected(fixed, to: stated))
    }

    // MARK: - What the paywall says afterwards

    func testNothingIsSaidWhenItWorkedOrThePersonClosedApplesSheet() {
        XCTAssertNil(PaywallNotice.after(StoreKitManager.PurchaseOutcome.purchased))
        XCTAssertNil(PaywallNotice.after(StoreKitManager.PurchaseOutcome.cancelled), "this used to raise \"Purchase Error\"")
        XCTAssertNil(PaywallNotice.after(StoreKitManager.RestoreOutcome.restored))
        XCTAssertNil(PaywallNotice.after(StoreKitManager.RestoreOutcome.cancelled))
    }

    /// Each of these used to read "Purchase failed. Please try again." under "Purchase Error".
    func testEveryOtherOutcomeHasItsOwnWords() {
        let pending = PaywallNotice.after(StoreKitManager.PurchaseOutcome.pending)
        XCTAssertEqual(pending?.title, L10n.string("Waiting for approval"))
        XCTAssertEqual(pending?.offersRetry, false, "buying again would not help")

        let failed = PaywallNotice.after(StoreKitManager.PurchaseOutcome.failed)
        XCTAssertEqual(failed?.title, L10n.string("The purchase didn't go through"))
        XCTAssertEqual(failed?.offersRetry, true)

        let unverified = PaywallNotice.after(StoreKitManager.PurchaseOutcome.unverified)
        XCTAssertEqual(unverified?.message, L10n.string("The App Store couldn't confirm this purchase. If you were charged, tap Restore purchases."))

        let nothing = PaywallNotice.after(StoreKitManager.RestoreOutcome.nothingToRestore)
        XCTAssertEqual(nothing?.title, L10n.string("Nothing to restore"))
        XCTAssertEqual(nothing?.message, L10n.string("There's no Pausely Pro subscription on this Apple Account."))
        XCTAssertEqual(nothing?.offersRetry, false)

        let unreachable = PaywallNotice.after(StoreKitManager.RestoreOutcome.failed)
        XCTAssertEqual(unreachable?.title, L10n.string("Couldn't restore"))
        XCTAssertEqual(unreachable?.offersRetry, true)

        let titles = [pending, failed, unverified, nothing, unreachable].compactMap { $0?.title }
        XCTAssertEqual(Set(titles).count, 5, "five outcomes, five different titles")
    }
}
