import Foundation

/// Saves and remembers payment methods ("Billed to" cards/accounts) for this account on this iPhone,
/// ordered by most recently used so adding another subscription on the same card takes one tap.
@MainActor
final class PaymentMethodStore: ObservableObject {
    static let shared = PaymentMethodStore()
    nonisolated static let storageKey = "saved_payment_methods_v1"
    nonisolated static let defaultPresets = ["Apple", "Google Play", "Amazon"]

    @Published private(set) var savedMethods: [String]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.savedMethods = Self.load(from: defaults)
    }

    private static func load(from defaults: UserDefaults) -> [String] {
        (defaults.stringArray(forKey: storageKey) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Saves a payment method and moves it to the front as most recently used.
    func record(_ raw: String?) {
        guard let cleaned = Self.normalized(raw) else { return }
        savedMethods.removeAll { $0.caseInsensitiveCompare(cleaned) == .orderedSame }
        savedMethods.insert(cleaned, at: 0)
        defaults.set(savedMethods, forKey: Self.storageKey)
    }

    /// Removes a previously saved payment method from quick-pick suggestions.
    func remove(_ method: String) {
        savedMethods.removeAll { $0.caseInsensitiveCompare(method) == .orderedSame }
        defaults.set(savedMethods, forKey: Self.storageKey)
    }

    /// Clears saved methods when an account is wiped or switched.
    func reset() {
        savedMethods = []
        defaults.removeObject(forKey: Self.storageKey)
    }

    /// Quick-pick suggestions: recently used saved cards first, then any cards already set on the
    /// user's subscriptions (A–Z), followed by standard store billing presets not already listed.
    func suggestions(for subscriptions: [Subscription], locale: Locale = L10n.locale) -> [String] {
        Self.mergedSuggestions(saved: savedMethods, subscriptions: subscriptions, locale: locale)
    }

    nonisolated static func normalized(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    nonisolated static func mergedSuggestions(saved: [String], subscriptions: [Subscription],
                                              locale: Locale = L10n.locale) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func appendIfNew(_ name: String) {
            let key = name.lowercased()
            if seen.insert(key).inserted { result.append(name) }
        }

        for method in saved {
            if let cleaned = normalized(method) { appendIfNew(cleaned) }
        }

        let fromSubs = subscriptions
            .compactMap { normalized($0.paymentMethod) }
            .sorted { SubscriptionGroups.areInAlphabeticalOrder($0, $1, locale: locale) }
        for method in fromSubs { appendIfNew(method) }

        for preset in defaultPresets { appendIfNew(preset) }
        return result
    }
}

/// Pure grouping of active subscriptions by payment card/method or billing cycle, with exact
/// currency-converted monthly totals and A–Z or highest-total sorting.
enum PaymentMethodGrouping {
    enum SortOrder: Equatable {
        case alphabetical
        case highestTotal
    }

    enum CadenceFilter: Equatable {
        case all
        case annual
        case monthly
    }

    struct CardSection: Identifiable, Equatable {
        /// Display name of the card/account (or billing cycle / category), or nil for subscriptions with no card set yet.
        let cardName: String?
        let subscriptions: [Subscription]
        let monthlyTotal: Decimal
        var annualTotal: Decimal = 0
        let isConverted: Bool
        let unconvertibleCount: Int

        var id: String { cardName?.lowercased() ?? "__unassigned__" }
    }

    static func sections(for subscriptions: [Subscription],
                         order: SortOrder = .alphabetical,
                         currency: String = CurrencyManager.shared.selectedCurrency,
                         rates: CurrencyRates = CurrencyManager.shared.rates,
                         locale: Locale = L10n.locale) -> [CardSection] {
        let active = subscriptions.charging
        var displayNameByKey: [String: String] = [:]
        var buckets: [String: [Subscription]] = [:]
        var unassigned: [Subscription] = []

        for sub in active {
            if let card = PaymentMethodStore.normalized(sub.paymentMethod) {
                let key = card.lowercased()
                if displayNameByKey[key] == nil { displayNameByKey[key] = card }
                buckets[key, default: []].append(sub)
            } else {
                unassigned.append(sub)
            }
        }

        var sections = buckets.keys.compactMap { key -> CardSection? in
            guard let name = displayNameByKey[key], let items = buckets[key] else { return nil }
            return makeSection(cardName: name, items: items, order: order, currency: currency, rates: rates, locale: locale)
        }.sorted { lhs, rhs in
            if order == .highestTotal, lhs.monthlyTotal != rhs.monthlyTotal {
                return lhs.monthlyTotal > rhs.monthlyTotal
            }
            return SubscriptionGroups.areInAlphabeticalOrder(lhs.cardName ?? "", rhs.cardName ?? "", locale: locale)
        }

        if !unassigned.isEmpty {
            sections.append(makeSection(cardName: nil, items: unassigned, order: order, currency: currency, rates: rates, locale: locale))
        }
        return sections
    }

    /// True for multi-month committed plans (yearly, semi-annual, quarterly) vs. monthly/shorter plans.
    static func isAnnualCadence(_ frequency: BillingFrequency) -> Bool {
        switch frequency {
        case .yearly, .semiannual, .quarterly: return true
        case .monthly, .biweekly, .weekly: return false
        }
    }

    /// Groups active subscriptions into Annual (yearly / semi-annual / quarterly) vs. Monthly
    /// (monthly / biweekly / weekly), optionally filtered to Annual-only or Monthly-only.
    static func annualVsMonthlySections(for subscriptions: [Subscription],
                                        filter: CadenceFilter = .all,
                                        order: SortOrder = .alphabetical,
                                        currency: String = CurrencyManager.shared.selectedCurrency,
                                        rates: CurrencyRates = CurrencyManager.shared.rates,
                                        locale: Locale = L10n.locale) -> [CardSection] {
        let active = subscriptions.charging
        let annualItems = active.filter { isAnnualCadence($0.billingFrequency) }
        let monthlyItems = active.filter { !isAnnualCadence($0.billingFrequency) }
        var result: [CardSection] = []
        if (filter == .all || filter == .annual), !annualItems.isEmpty {
            result.append(makeSection(cardName: L10n.string("Annual"), items: annualItems, order: order,
                                      currency: currency, rates: rates, locale: locale))
        }
        if (filter == .all || filter == .monthly), !monthlyItems.isEmpty {
            result.append(makeSection(cardName: L10n.string("Monthly"), items: monthlyItems, order: order,
                                      currency: currency, rates: rates, locale: locale))
        }
        if order == .highestTotal {
            return result.sorted { $0.monthlyTotal > $1.monthlyTotal }
        }
        return result
    }

    /// Groups active subscriptions by category (built-in, Business, and personal custom categories)
    /// with exact converted monthly totals, sorted A–Z or highest-cost first.
    static func categorySections(for subscriptions: [Subscription],
                                 order: SortOrder = .alphabetical,
                                 currency: String = CurrencyManager.shared.selectedCurrency,
                                 rates: CurrencyRates = CurrencyManager.shared.rates,
                                 locale: Locale = L10n.locale) -> [CardSection] {
        var displayNameByKey: [String: String] = [:]
        var buckets: [String: [Subscription]] = [:]
        for sub in subscriptions.charging {
            let label = SubscriptionCategory.localizedLabel(for: sub.category)
            let key = label.lowercased()
            if displayNameByKey[key] == nil { displayNameByKey[key] = label }
            buckets[key, default: []].append(sub)
        }
        return buckets.keys.compactMap { key -> CardSection? in
            guard let name = displayNameByKey[key], let items = buckets[key] else { return nil }
            return makeSection(cardName: name, items: items, order: order,
                               currency: currency, rates: rates, locale: locale)
        }.sorted { lhs, rhs in
            if order == .highestTotal, lhs.monthlyTotal != rhs.monthlyTotal {
                return lhs.monthlyTotal > rhs.monthlyTotal
            }
            return SubscriptionGroups.areInAlphabeticalOrder(lhs.cardName ?? "", rhs.cardName ?? "", locale: locale)
        }
    }

    private static func makeSection(cardName: String?, items: [Subscription], order: SortOrder,
                                    currency: String, rates: CurrencyRates, locale: Locale) -> CardSection {
        let sorted: [Subscription]
        switch order {
        case .alphabetical:
            sorted = items.sorted {
                SubscriptionGroups.areInAlphabeticalOrder($0.name, $1.name,
                                                          tieBreaker: $0.id.uuidString, $1.id.uuidString,
                                                          locale: locale)
            }
        case .highestTotal:
            func cost(_ sub: Subscription) -> Decimal { sub.monthlyCost(in: currency, rates: rates) ?? -1 }
            sorted = items.sorted { lhs, rhs in
                let lc = cost(lhs), rc = cost(rhs)
                if lc != rc { return lc > rc }
                return SubscriptionGroups.areInAlphabeticalOrder(lhs.name, rhs.name,
                                                                 tieBreaker: lhs.id.uuidString, rhs.id.uuidString,
                                                                 locale: locale)
            }
        }
        let total = sorted.monthlyTotal(in: currency, rates: rates)
        let annual = sorted.annualTotal(in: currency, rates: rates)
        let converted = sorted.isConverted(to: currency)
        let unconvertible = sorted.filter { $0.monthlyCost(in: currency, rates: rates) == nil }.count
        return CardSection(cardName: cardName, subscriptions: sorted, monthlyTotal: total, annualTotal: annual,
                           isConverted: converted, unconvertibleCount: unconvertible)
    }

    /// Number of distinct cards currently assigned to active subscriptions.
    static func cardCount(in subscriptions: [Subscription]) -> Int {
        Set(subscriptions.charging.compactMap { PaymentMethodStore.normalized($0.paymentMethod)?.lowercased() }).count
    }
}
