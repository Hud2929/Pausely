import Foundation

/// The Subscriptions list, grouped by state and sorted automatically in A–Z order inside each group.
/// State is shown by the group a row is in, so rows don't need coloured badges.
enum SubscriptionGroups {
    enum Group: Int, CaseIterable, Identifiable {
        case decide, active, cancelled
        var id: Int { rawValue }
    }

    struct Section: Identifiable, Equatable {
        let group: Group
        let subscriptions: [Subscription]
        var id: Int { group.rawValue }
    }

    /// Which group a subscription belongs to today.
    static func group(for sub: Subscription, pending: Set<UUID>) -> Group {
        if sub.status == .cancelled { return .cancelled }
        if pending.contains(sub.id) { return .decide }
        return .active
    }

    /// Locale-aware, case- and diacritic-insensitive A–Z ordering for subscription and service names,
    /// with natural number order ("2" before "10") and a deterministic tie-breaker.
    static func areInAlphabeticalOrder(_ lhsName: String, _ rhsName: String,
                                       tieBreaker lhsID: String = "", _ rhsID: String = "",
                                       locale: Locale = L10n.locale) -> Bool {
        let lhsTrimmed = lhsName.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsTrimmed = rhsName.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = lhsTrimmed.compare(rhsTrimmed,
                                         options: [.caseInsensitive, .diacriticInsensitive, .numeric, .widthInsensitive],
                                         locale: locale)
        if primary != .orderedSame { return primary == .orderedAscending }
        let secondary = lhsName.compare(rhsName, options: [.numeric], locale: locale)
        if secondary != .orderedSame { return secondary == .orderedAscending }
        if lhsName != rhsName { return lhsName < rhsName }
        return lhsID < rhsID
    }

    /// Sections in display order (`Needs a decision`, `Active`, `Cancelled`), empty ones left out.
    /// Every section is sorted automatically in A–Z order by name.
    static func sections(_ subscriptions: [Subscription], pending: Set<UUID>,
                         locale: Locale = L10n.locale) -> [Section] {
        var buckets: [Group: [Subscription]] = [:]
        for sub in subscriptions {
            buckets[group(for: sub, pending: pending), default: []].append(sub)
        }
        return Group.allCases.compactMap { group in
            guard let items = buckets[group], !items.isEmpty else { return nil }
            let sorted = items.sorted {
                areInAlphabeticalOrder($0.name, $1.name,
                                       tieBreaker: $0.id.uuidString, $1.id.uuidString,
                                       locale: locale)
            }
            return Section(group: group, subscriptions: sorted)
        }
    }
}
