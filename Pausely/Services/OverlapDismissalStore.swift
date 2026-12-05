import Foundation

/// Remembers individual subscriptions the user marked as "Not overlapping" inside a specific
/// overlap cluster (for example, keeping multiple distinct Claude accounts or dismissing a false
/// positive). Scoped per user and wiped on sign-out/account switch via `LocalUserData`.
@MainActor
final class OverlapDismissalStore: ObservableObject {
    static let shared = OverlapDismissalStore()
    nonisolated static let storageKey = "dismissed_overlap_items"

    private let defaults: UserDefaults
    @Published private(set) var dismissedKeys: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.dismissedKeys = Set(defaults.stringArray(forKey: Self.storageKey) ?? [])
    }

    var excludedCount: Int { dismissedKeys.count }

    /// Marks one subscription as not overlapping inside `cluster`.
    func exclude(subscriptionId: UUID, from cluster: OverlapDetector.Cluster) {
        let key = OverlapDetector.exclusionKey(subscriptionId: subscriptionId, cluster: cluster)
        guard dismissedKeys.insert(key).inserted else { return }
        persist()
    }

    /// Removes an exclusion so the subscription can be grouped again.
    func restore(subscriptionId: UUID, to cluster: OverlapDetector.Cluster) {
        let key = OverlapDetector.exclusionKey(subscriptionId: subscriptionId, cluster: cluster)
        guard dismissedKeys.remove(key) != nil else { return }
        persist()
    }

    /// Restores every subscription the user previously removed from overlapping groups.
    func restoreAll() {
        guard !dismissedKeys.isEmpty else { return }
        dismissedKeys.removeAll()
        persist()
    }

    func reset() {
        dismissedKeys.removeAll()
        defaults.removeObject(forKey: Self.storageKey)
    }

    private func persist() {
        defaults.set(Array(dismissedKeys).sorted(), forKey: Self.storageKey)
    }
}
