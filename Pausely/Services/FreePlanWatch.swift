import Foundation

/// The person's own choice of which subscriptions the free plan tracks (`FreeTier.onHold`), made in the
/// picker. Kept on this iPhone only: another device holds the most expensive until it is chosen there.
@MainActor
final class FreePlanPicks: ObservableObject {
    static let shared = FreePlanPicks()
    nonisolated static let storageKey = "free_plan_picked_ids"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Read each time, so a value put back (a test's sandbox, a wipe) is believed at once.
    var ids: [UUID] {
        (defaults.stringArray(forKey: Self.storageKey) ?? []).compactMap(UUID.init(uuidString:))
    }

    /// Saved in order; a repeat keeps its first place.
    func set(_ ids: [UUID]) {
        objectWillChange.send()
        var seen = Set<UUID>()
        let unique = ids.filter { seen.insert($0).inserted }
        if unique.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            defaults.set(unique.map(\.uuidString), forKey: Self.storageKey)
        }
    }

    func clear() { set([]) }
}

/// The free plan's limit on what is already listed. Without Pro, and with more charging than the free
/// limit (FreeTier), the plan tracks that many and holds the rest: they stay on the
/// list and in the account, untouched, and are left out of the totals, reminders, widgets, Insights and
/// the calendar export. Nothing is deleted, so a lapse that wasn't one (StoreKit slow to answer) costs
/// nothing, and Pro coming back holds nothing again with no other step.
@MainActor
enum FreePlanWatch {
    /// Whether the limit applies now. Demo launches keep their lists whole (captures and UI tests run
    /// without Pro on seven or fifteen), unless `--demo-on-hold` asks for this state.
    static var applies: Bool {
        guard !PaymentManager.shared.isUnlocked(.unlimitedSubscriptions) else { return false }
        return !LaunchFlag.isDemoLaunch || LaunchFlag.isSet("--demo-on-hold")
    }

    static func onHold(in subscriptions: [Subscription]) -> Set<UUID> {
        FreeTier.onHold(in: subscriptions, isPro: !applies, picked: FreePlanPicks.shared.ids, yearlyCost: yearlyCost())
    }

    static func tracked(_ subscriptions: [Subscription]) -> [Subscription] {
        FreeTier.tracked(subscriptions, isPro: !applies, picked: FreePlanPicks.shared.ids, yearlyCost: yearlyCost())
    }

    /// The picker's save: these are tracked first, and everything that follows from the list is redone.
    static func choose(_ ids: [UUID]) async {
        FreePlanPicks.shared.set(ids)
        await refresh()
    }

    /// What the reminders were last planned without (ReminderScheduler), so a new exchange rate that moves
    /// what is held moves the reminders too (`SubscriptionStore.ratesMoved`).
    static var heldInReminders: Set<UUID> = []

    /// After the tier or the picks change: the totals, the widgets, the reminders and every screen.
    static func refresh() async {
        let store = SubscriptionStore.shared
        store.objectWillChange.send()
        store.calculateTotals()
        if !store.isHidden { WidgetDataStore.shared.publish(subscriptions: store.subscriptions) }
        await ReminderScheduler.shared.reschedule(store.subscriptions)
    }

    /// Ranked in one currency, the display currency; a currency with no rate ranks last.
    private static func yearlyCost() -> (Subscription) -> Decimal {
        let display = CurrencyManager.shared.selectedCurrency
        let rates = CurrencyManager.shared.rates
        return { rates.convert($0.annualCost, from: $0.currency, to: display) ?? 0 }
    }
}

extension TallyLine {
    /// A held subscription as the "kept for later" rows and their yearly sum read it. Only for showing:
    /// the subscription itself stays on the list.
    init(heldOnFreePlan sub: Subscription) {
        self.init(name: sub.name, category: sub.category ?? SubscriptionCategory.other.rawValue, amount: sub.amount,
                  currency: sub.currency, isConfirmed: true, frequency: sub.billingFrequency, existingId: sub.id,
                  notifyBeforeDays: sub.notifyBeforeDays)
    }
}

extension SubscriptionStore {
    /// After a new display currency or exchange rate: the widgets, and the reminders when what the plan
    /// holds moved (it ranks by what each costs a year in the display currency).
    func ratesMoved() {
        guard !isHidden else { return }
        WidgetDataStore.shared.publish(subscriptions: subscriptions)
        guard FreePlanWatch.onHold(in: subscriptions) != FreePlanWatch.heldInReminders else { return }
        let list = subscriptions
        Task { await ReminderScheduler.shared.reschedule(list) }
    }

    /// The list as the plan tracks it: everything but what the free plan holds (`FreePlanWatch`).
    /// Totals, reminders, widgets, Insights, Coming up and the calendar export read this.
    var tracked: [Subscription] { FreePlanWatch.tracked(subscriptions) }

    /// What the free plan holds, most expensive first. Empty with Pro.
    var onHold: [Subscription] {
        let held = FreePlanWatch.onHold(in: subscriptions)
        guard !held.isEmpty else { return [] }
        let display = CurrencyManager.shared.selectedCurrency
        let rates = CurrencyManager.shared.rates
        func yearly(_ sub: Subscription) -> Decimal { rates.convert(sub.annualCost, from: sub.currency, to: display) ?? 0 }
        return subscriptions.filter { held.contains($0.id) }.sorted { yearly($0) > yearly($1) }
    }
}
