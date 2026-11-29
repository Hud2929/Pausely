import Foundation

/// Every "Decide later" given a time (`DecideLater.Deferral`): which subscription, when, and when to
/// ask. Kept on this iPhone only, never sent anywhere. Its entries for a subscription go once that
/// subscription is kept, cancelled or removed, and the whole log goes with the rest of the person's
/// data on this iPhone (`LocalUserData`), on signing out too.
@MainActor
final class DecideLaterLog: ObservableObject {
    static let shared = DecideLaterLog()
    static let storageKey = "decide_later_v1"

    @Published private(set) var entries: [DecideLater.Deferral] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([DecideLater.Deferral].self, from: data) {
            entries = saved
        }
    }

    func record(_ deferral: DecideLater.Deferral) {
        entries.append(deferral)
        save()
    }

    /// Drops what a decision since has cleared. Called whenever reminders are planned, which every
    /// keep, cancel and removal does.
    func prune(events: [LifecycleEvent]) {
        let standing = DecideLater.standing(entries, events: events)
        guard standing != entries else { return }
        entries = standing
        save()
    }

    func removeAll() {
        entries = []
        defaults.removeObject(forKey: Self.storageKey)
    }

    private func save() {
        if entries.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
