import Foundation

/// Saves and remembers user-created subscription categories for this account on this iPhone.
/// Also surfaces custom categories already saved on synced subscriptions so they follow across devices.
@MainActor
final class CustomCategoryStore: ObservableObject {
    static let shared = CustomCategoryStore()
    nonisolated static let storageKey = "custom_categories_v1"

    @Published private(set) var categories: [String]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.categories = Self.load(from: defaults)
    }

    private static func load(from defaults: UserDefaults) -> [String] {
        (defaults.stringArray(forKey: storageKey) ?? [])
            .compactMap(Self.normalized)
    }

    nonisolated static func normalized(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// True if `name` matches a built-in category (by rawValue, English displayName, or localizedName).
    nonisolated static func builtInMatch(for name: String) -> SubscriptionCategory? {
        SubscriptionCategory.allCases.first {
            $0.rawValue.caseInsensitiveCompare(name) == .orderedSame
                || $0.displayName.caseInsensitiveCompare(name) == .orderedSame
                || $0.localizedName.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// Saves a new custom category and returns the canonical name to assign to the subscription.
    /// If the typed name matches a built-in category (other than `.other`), returns that built-in name.
    @discardableResult
    func save(_ raw: String) -> String? {
        guard let cleaned = Self.normalized(raw) else { return nil }
        if let builtIn = Self.builtInMatch(for: cleaned), builtIn != .other {
            return builtIn.displayName
        }
        categories.removeAll { $0.caseInsensitiveCompare(cleaned) == .orderedSame }
        categories.append(cleaned)
        categories.sort { SubscriptionGroups.areInAlphabeticalOrder($0, $1) }
        defaults.set(categories, forKey: Self.storageKey)
        return cleaned
    }

    /// How many subscriptions carry this category, whatever their state: a cancelled one keeps its category.
    nonisolated static func useCount(of name: String, in subscriptions: [Subscription]) -> Int {
        guard let wanted = normalized(name) else { return 0 }
        return subscriptions.filter { normalized($0.category)?.caseInsensitiveCompare(wanted) == .orderedSame }.count
    }

    enum Deletion: Equatable {
        case deleted
        /// Nothing was deleted: this many subscriptions use the category.
        case inUse(Int)
        /// One the app comes with. Those stay.
        case builtIn
    }

    /// Deletes a category the person made, but only once no subscription uses it (the owner, 2026-12-06:
    /// "allow delete if the category is not used ... it won't delete until you remove them").
    func delete(_ name: String, usedBy subscriptions: [Subscription]) -> Deletion {
        if Self.builtInMatch(for: name) != nil { return .builtIn }
        let uses = Self.useCount(of: name, in: subscriptions)
        guard uses == 0 else { return .inUse(uses) }
        remove(name)
        return .deleted
    }

    func remove(_ name: String) {
        categories.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
        defaults.set(categories, forKey: Self.storageKey)
    }

    func reset() {
        categories = []
        defaults.removeObject(forKey: Self.storageKey)
    }

    /// All personal custom categories: saved locally plus any custom categories on existing subscriptions.
    func allCustom(for subscriptions: [Subscription], locale: Locale = L10n.locale) -> [String] {
        Self.mergedCustom(saved: categories, subscriptions: subscriptions, locale: locale)
    }

    nonisolated static func mergedCustom(saved: [String], subscriptions: [Subscription],
                                         locale: Locale = L10n.locale) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func appendIfCustom(_ raw: String?) {
            guard let cleaned = normalized(raw) else { return }
            if builtInMatch(for: cleaned) != nil { return }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted { result.append(cleaned) }
        }

        for item in saved { appendIfCustom(item) }
        for sub in subscriptions { appendIfCustom(sub.category) }

        return result.sorted { SubscriptionGroups.areInAlphabeticalOrder($0, $1, locale: locale) }
    }

    /// Built-in categories offered in the picker (excludes `.other`, which is replaced by "Create your own"),
    /// automatically sorted A–Z by localized name.
    nonisolated static var builtInChoices: [SubscriptionCategory] {
        SubscriptionCategory.allCases
            .filter { $0 != .other }
            .sorted { SubscriptionGroups.areInAlphabeticalOrder($0.localizedName, $1.localizedName) }
    }
}
