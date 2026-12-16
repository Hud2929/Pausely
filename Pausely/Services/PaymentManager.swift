//
//  PaymentManager.swift
//  Pausely
//
//  The free tier, the Pro tiers and which one this person has. StoreKit itself is StoreKitManager's;
//  what Pro unlocks lives in ProFeature.swift.
//

import Foundation

/// The free tier. One value, used by the store limit, the paywall and the copy in the listing.
enum FreeTier {
    static let subscriptionLimit = 5
    /// Total on-device screenshot imports included on the free plan.
    static let screenshotImportLimit = 1
    static let screenshotImportsUsedKey = "free_screenshot_imports_used"

    /// How many of the free plan's places a list takes: the subscriptions that are charging. A
    /// cancelled one is history and takes none, so cancelling (which is what the app is for) makes
    /// room. Every screen and importer asks here; nothing else compares a count with the limit.
    static func used(by subscriptions: [Subscription]) -> Int {
        subscriptions.charging.count
    }

    /// The places left on the free plan.
    static func room(in subscriptions: [Subscription]) -> Int {
        max(0, subscriptionLimit - used(by: subscriptions))
    }

    /// Whether a list holds more than the free plan tracks. The first run's reveal asks, so it
    /// can say so before the account is made (it used to be learnt on Home, afterwards).
    static func isExceeded(by subscriptions: [Subscription]) -> Bool {
        used(by: subscriptions) > subscriptionLimit
    }

    /// How many free screenshot imports have been used on this device.
    static func screenshotImportsUsed(defaults: UserDefaults = .standard) -> Int {
        max(0, defaults.integer(forKey: screenshotImportsUsedKey))
    }

    /// Free screenshot imports remaining on this device (`nil` for Pro, which is unlimited).
    static func screenshotImportsRemaining(isPro: Bool, used: Int) -> Int? {
        isPro ? nil : max(0, screenshotImportLimit - max(0, used))
    }

    /// Records one completed free screenshot import on this device.
    static func recordScreenshotImportUse(defaults: UserDefaults = .standard) {
        let next = screenshotImportsUsed(defaults: defaults) + 1
        defaults.set(next, forKey: screenshotImportsUsedKey)
    }

    /// Clears the recorded free screenshot import count (used by UI-test state resets and tests).
    static func resetScreenshotImportsUsed(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: screenshotImportsUsedKey)
    }

    /// The charging subscriptions the free plan does not track: on hold, kept on the list and in the
    /// account, but out of the totals, reminders and widgets until there's room or Pro returns. None
    /// for Pro, and none while `subscriptionLimit` or fewer charge. Otherwise the plan tracks
    /// `subscriptionLimit` of them: the person's picks first, in their order, then the most expensive,
    /// the older first on a tie, then by id, so devices with the same list, rates and picks hold the same
    /// ones (picks are kept on this device only: FreePlanPicks). Pausely's own line goes after every other
    /// unpicked one: without Pro it is a line left over.
    static func onHold(in subscriptions: [Subscription], isPro: Bool, picked: [UUID] = [],
                       yearlyCost: (Subscription) -> Decimal) -> Set<UUID> {
        guard !isPro, isExceeded(by: subscriptions) else { return [] }
        let charging = subscriptions.charging
        let order = Dictionary(picked.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let costs = Dictionary(charging.map { ($0.id, yearlyCost($0)) }, uniquingKeysWith: { first, _ in first })
        let ranked = charging.sorted { lhs, rhs in
            switch (order[lhs.id], order[rhs.id]) {
            case let (l?, r?): return l < r
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): break
            }
            if lhs.isPausely != rhs.isPausely { return rhs.isPausely }
            let (lCost, rCost) = (costs[lhs.id] ?? 0, costs[rhs.id] ?? 0)
            if lCost != rCost { return lCost > rCost }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return Set(ranked.dropFirst(subscriptionLimit).map(\.id))
    }

    /// The list without the subscriptions on hold, in its own order.
    static func tracked(_ subscriptions: [Subscription], isPro: Bool, picked: [UUID] = [],
                        yearlyCost: (Subscription) -> Decimal) -> [Subscription] {
        let held = onHold(in: subscriptions, isPro: isPro, picked: picked, yearlyCost: yearlyCost)
        return held.isEmpty ? subscriptions : subscriptions.filter { !held.contains($0.id) }
    }
}

/// Launch prices in USD, for internal sums only. Never shown and never saved as what someone pays:
/// Apple sets each country's price, and only StoreKit knows it.
enum ProPricing {
    static let annualUSD = Decimal(string: "29.99")!
}

// MARK: - Subscription Tier
enum SubscriptionTier: String, CaseIterable, Comparable, Codable {
    case free = "free"
    case pro = "pro"
    case proAnnual = "pro_annual"
    
    static func < (lhs: SubscriptionTier, rhs: SubscriptionTier) -> Bool {
        let order: [SubscriptionTier] = [.free, .pro, .proAnnual]
        guard let lhsIndex = order.firstIndex(of: lhs),
              let rhsIndex = order.firstIndex(of: rhs) else { return false }
        return lhsIndex < rhsIndex
    }
}

// MARK: - Payment Manager
@MainActor
final class PaymentManager: ObservableObject {
    static let shared = PaymentManager()
    
    // MARK: - State
    private(set) var hasStoreKitEntitlement = false
    private(set) var currentTier: SubscriptionTier = .free {
        didSet {
            guard oldValue != currentTier else { return }
            AppSettings.shared.currentTier = currentTier
            objectWillChange.send()
            // Auto-add or reconcile Pausely Pro in the list on upgrade and on Monthly ↔ Annual switches.
            if currentTier > .free {
                Task { await autoAddPauselyProIfNeeded() }
            }
        }
    }

    // MARK: - Debug Override
    #if DEBUG
    private var debugPremiumOverride: Bool {
        UserDefaults.standard.bool(forKey: "debug_premium_override")
    }

    private var debugFreePro: Bool {
        UserDefaults.standard.bool(forKey: "debug_free_pro")
    }
    #else
    private var debugPremiumOverride: Bool { false }
    private var debugFreePro: Bool { false }
    #endif

    /// The effective tier including debug override.
    /// Writes still go to `currentTier` so StoreKit and purchase flows work normally.
    private var resolvedTier: SubscriptionTier {
        debugFreePro ? .pro : currentTier
    }

    /// Whether this person has Pro, by any route: an App Store subscription or a grant on the account.
    var isPremium: Bool {
        #if DEBUG
        // `--demo-pro` (captures and UI tests): the app as someone with Pro sees it.
        if debugPremiumOverride || LaunchFlag.value(of: "--demo-pro") != nil { return true }
        #endif
        return resolvedTier > .free
    }


    
    // MARK: - Initialization
    private init() {
        #if DEBUG
        if debugPremiumOverride {
            self.currentTier = .pro
        } else {
            self.currentTier = AppSettings.shared.currentTier
        }
        #else
        // 1. Restore persisted tier first (survives app restarts)
        self.currentTier = AppSettings.shared.currentTier
        #endif

        Task {
            // 2. Ask the App Store (may lower the tier if the subscription ended or was refunded)
            await updateCurrentEntitlements()
            // 3. Pausely's own line, for someone who already has Pro
            await autoAddPauselyProIfNeeded()
        }
    }

    // MARK: - Entitlements

    /// Reads what the App Store says is paid for and sets the tier from it: up when something was
    /// bought, down when it ended, was refunded or was revoked. Runs at launch, after a purchase or
    /// restore, on every transaction update and whenever the app comes to the front.
    func updateCurrentEntitlements() async {
        let before = currentTier
        let storeKitTier = await StoreKitManager.shared.entitledTier()
        hasStoreKitEntitlement = (storeKitTier != nil && storeKitTier! > .free)
        currentTier = Self.resolveTier(storeKit: storeKitTier, hasGrant: hasProGrant)
        if before > .free, currentTier == .free {
            await endPauselyLine()
        } else if storeKitTier != nil {
            await reconcilePauselyLineRenewal()
        }
        // When Pro lapses or resumes, what the free plan holds changes (`FreeTier.onHold`), and so do Pause
        // Plan's reminders: totals, widgets and reminders follow. Lines kept for later join the list when
        // Pro returns by any route (an offer code, a grant, another device), not only through the paywall.
        if (before > .free) != (currentTier > .free) {
            await FreePlanWatch.refresh()
            let store = SubscriptionStore.shared
            let firstSync = AuthManager.shared.isSignedIntoCloud
                && SubscriptionStore.isFirstSync(for: AuthManager.shared.currentUser?.id)
            // Not onto a list the server hasn't answered for yet: the first fetch's merge could then repeat a name.
        let fetched = !AuthManager.shared.isSignedIntoCloud || store.lastFetchDate != nil
        if currentTier > .free, !store.isHidden, !store.isLoading, !firstSync, fetched {
                await TallyImporter.importWaiting(into: store)
            }
        }
    }

    /// Reconciles Pausely Pro's own subscription row with StoreKit's `willRenew`: if the person
    /// turned off auto-renewal in Apple Subscriptions while their paid period or free trial runs out,
    /// mark the line cancelled immediately so it stops firing renewal reminders and inflating totals.
    func reconcilePauselyLineRenewal() async {
        guard currentTier > .free,
              AuthManager.shared.isAuthenticated,
              !SubscriptionStore.shared.isHidden,
              let own = await StoreKitManager.shared.ownSubscription(for: currentTier) else { return }
        let store = SubscriptionStore.shared
        guard let existing = store.subscriptions.first(where: \.isPausely) else { return }
        if own.willRenew == false, existing.renewsAutomatically {
            await endPauselyLine()
        } else if own.willRenew != false, existing.status == .cancelled,
                  UserDefaults.standard.string(forKey: pauselyLineEndedKey) == existing.id.uuidString,
                  let restarted = Self.restarted(existing, to: own, endedByTheApp: true, now: Date()) {
            UserDefaults.standard.removeObject(forKey: pauselyLineEndedKey)
            await store.updateSubscription(restarted)
        }
    }

    /// Pro comes from an active App Store subscription (a billing grace period counts: StoreKit keeps
    /// it in `currentEntitlements`) or from an admin grant on the account. A subscription that ended
    /// or was refunded leaves only the grant; without one the tier is Free.
    static func resolveTier(storeKit: SubscriptionTier?, hasGrant: Bool) -> SubscriptionTier {
        if let storeKit, storeKit > .free { return storeKit }
        return hasGrant ? .pro : .free
    }

    // MARK: - Admin grant (profiles.is_pro), kept apart from StoreKit in Keychain

    private let proGrantKey = "pausely_pro_grant"

    private var hasProGrant: Bool {
        guard !AuthManager.shared.isGuest else { return false }
        return KeychainManager.shared.get(proGrantKey) == "true"
    }

    /// Synchronously clears the account-linked Pro grant from Keychain (used on every sign-out path
    /// so an un-awaited Task can never race a subsequent sign-in or leave a signed-out grant behind).
    func clearProGrantSynchronously() {
        UserDefaults.standard.removeObject(forKey: proGrantKey)
        KeychainManager.shared.delete(key: proGrantKey)
        Task { await updateCurrentEntitlements() }
    }

    /// Called with the account's `is_pro` on sign-in, and with false on sign-out or account deletion.
    /// Stored in Keychain (AfterFirstUnlockThisDeviceOnly) instead of plaintext UserDefaults.
    func setProGrant(_ active: Bool) async {
        UserDefaults.standard.removeObject(forKey: proGrantKey)
        if active, !AuthManager.shared.isGuest {
            KeychainManager.shared.save("true", forKey: proGrantKey)
        } else {
            KeychainManager.shared.delete(key: proGrantKey)
        }
        await updateCurrentEntitlements()
    }
    
    // MARK: - Feature Checks
    
    /// Whether one more subscription that charges fits: always with Pro, otherwise while the free
    /// plan has a place left (`FreeTier.room`).
    func hasRoom(in subscriptions: [Subscription]) -> Bool {
        ProFeature.canAddSubscription(currentCount: FreeTier.used(by: subscriptions), isPro: isPremium)
    }

    // MARK: - Pausely's own line in the list

    private let pauselyProAutoAddedKey = "pausely_pro_auto_added"
    /// The name of Pausely's own line in the list.
    nonisolated static let ownName = "Pausely Pro"

    /// Pausely Pro as a line in the person's own list, so the app watches its own cost like any other.
    /// Everything on it is the App Store's: the price and currency for this storefront, whether the
    /// free trial is running, and the day it next charges.
    static func pauselyLine(_ own: StoreKitManager.OwnSubscription) -> Subscription {
        Subscription(
            name: ownName,
            category: SubscriptionCategory.productivity.rawValue,
            amount: own.price,
            currency: own.currency,
            billingFrequency: own.tier == .proAnnual ? .yearly : .monthly,
            nextBillingDate: own.renews,
            trialEndsAt: own.isTrial ? own.renews : nil,
            status: own.isTrial ? .trial : .active,
            paymentMethod: "Apple"
        )
    }

    /// A line that is already there, brought in step with the App Store's price, currency, billing
    /// cycle, Apple payment method, and (when switching between Monthly and Annual) renewal date and trial status.
    /// Earlier versions could add it at US launch prices for any country.
    static func corrected(_ line: Subscription, to own: StoreKitManager.OwnSubscription) -> Subscription? {
        let frequency: BillingFrequency = own.tier == .proAnnual ? .yearly : .monthly
        let switchedPlan = line.billingFrequency != frequency
        let missingAppleMethod = (line.paymentMethod ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard switchedPlan || missingAppleMethod || line.amount != own.price || line.currency != own.currency else { return nil }
        var fixed = line
        fixed.amount = own.price
        fixed.currency = own.currency
        fixed.billingFrequency = frequency
        if missingAppleMethod { fixed.paymentMethod = "Apple" }
        if switchedPlan {
            if let renews = own.renews { fixed.nextBillingDate = renews }
            fixed.status = own.isTrial ? .trial : .active
            fixed.trialEndsAt = own.isTrial ? own.renews : nil
        }
        return fixed
    }

    /// Adds Pausely Pro to the list once, when the App Store has stated its price and a verified
    /// purchase exists. Until both are known nothing is added (a person given Pro on their account
    /// pays nothing, so gets no line); this runs again at launch, when prices load and when Pro begins.
    /// Pass `readdIfRemoved: true` on an explicit Win-Back free-days claim so its reminder always fires.
    func autoAddPauselyProIfNeeded(readdIfRemoved: Bool = false) async {
        guard currentTier > .free else { return }
        let store = SubscriptionStore.shared
        guard AuthManager.shared.isAuthenticated, !store.isHidden else { return }
        if AuthManager.shared.isSignedIntoCloud,
           SubscriptionStore.isFirstSync(for: AuthManager.shared.currentUser?.id) {
            return
        }
        guard let own = await StoreKitManager.shared.ownSubscription(for: currentTier) else { return }

        if let existing = store.subscriptions.first(where: \.isPausely) {
            var line = Self.corrected(existing, to: own) ?? existing
            if own.willRenew == false, let ended = Self.ended(line) {
                UserDefaults.standard.set(existing.id.uuidString, forKey: pauselyLineEndedKey)
                line = ended
            } else {
                let endedHere = UserDefaults.standard.string(forKey: pauselyLineEndedKey) == existing.id.uuidString
                if (endedHere || readdIfRemoved), own.willRenew != false, await StoreKitManager.shared.entitledTier() != nil,
                   let restarted = Self.restarted(line, to: own, endedByTheApp: true, now: Date()) {
                    line = restarted
                    UserDefaults.standard.removeObject(forKey: pauselyLineEndedKey)
                }
            }
            if line != existing { await store.updateSubscription(line) }
            UserDefaults.standard.set(true, forKey: pauselyProAutoAddedKey)
            return
        }
        // Do not auto-add a brand-new row if the person already cancelled auto-renewal in Apple Settings.
        guard own.willRenew != false else { return }
        // Added once. If the person removed it, or tracks it under their own name, it stays that way
        // unless they just explicitly claimed a Win-Back free trial that promises a reminder.
        if !readdIfRemoved {
            guard !UserDefaults.standard.bool(forKey: pauselyProAutoAddedKey),
                  !store.subscriptions.contains(where: { $0.name.lowercased().contains("pausely") }) else { return }
        } else {
            guard !store.subscriptions.contains(where: { $0.name.lowercased().contains("pausely") }) else { return }
        }

        do {
            _ = try await store.addSubscription(Self.pauselyLine(own))
            UserDefaults.standard.set(true, forKey: pauselyProAutoAddedKey)
        } catch {
            // The free limit can't refuse it (Pro is unlimited); logged in case a new refusal appears.
            PauselyLogger.error("Could not add Pausely Pro to the list: \(error)", category: "Payment")
        }
    }

    /// The id of the Pausely line the app itself ended, so only that one is started again.
    private let pauselyLineEndedKey = "pausely_pro_line_ended"

    /// Pro ended (a refund, a revocation, or the plan ran out): Pausely's own line stops charging, so
    /// it no longer takes a free place, counts in what the person pays or waits for a charge that will
    /// not come. It is not logged as the person's decision and no rating is asked for. If Pro comes
    /// back, `autoAddPauselyProIfNeeded` starts this line again.
    func endPauselyLine() async {
        let store = SubscriptionStore.shared
        guard let line = store.subscriptions.first(where: \.isPausely), let ended = Self.ended(line) else { return }
        UserDefaults.standard.set(line.id.uuidString, forKey: pauselyLineEndedKey)
        await store.updateSubscription(ended)
    }

    /// The line once Pro has ended, or nil when it is not charging anyway.
    static func ended(_ line: Subscription) -> Subscription? {
        guard line.status == .active || line.status == .trial else { return nil }
        var ended = line
        ended.status = .cancelled
        return ended
    }

    /// The line started again when Pro is back, with the App Store's dates. Only a line the app ended
    /// itself, and only while the App Store's period runs: one the person marked cancelled stays as
    /// they left it.
    static func restarted(_ line: Subscription, to own: StoreKitManager.OwnSubscription,
                          endedByTheApp: Bool, now: Date) -> Subscription? {
        guard endedByTheApp, line.status == .cancelled, let renews = own.renews, renews > now else { return nil }
        var restarted = line
        restarted.status = own.isTrial ? .trial : .active
        restarted.nextBillingDate = renews
        restarted.trialEndsAt = own.isTrial ? renews : nil
        return restarted
    }
}
