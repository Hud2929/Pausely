import Foundation

/// What a search read, per inbox and in all, and the copy of it kept with the facts it found.
extension InboxScanner {
    struct AccountStats: Equatable, Codable {
        var candidates = 0
        var checked = 0
        var read = 0
        var receipts = 0
        var incremental = false
        /// The search found as many possible receipts as one search reads; older ones were left.
        var capped = false
    }

    struct ScanStats: Equatable, Codable {
        var emailsChecked = 0
        var bodiesRead = 0
        var receipts = 0
        var aiAssisted = 0
        var purchasesIgnored = 0
        var confirmed = 0
        var perAccount: [String: AccountStats] = [:]
        /// The person stopped the search: what is shown is from what was read before that.
        var stopped = false
        var capped: Bool { perAccount.values.contains(where: \.capped) }
        /// Every inbox searched only mail newer than its last search.
        var onlyNewMail: Bool { !perAccount.isEmpty && perAccount.values.allSatisfy(\.incremental) }
    }

    /// What the last search read, kept with the facts it found: after a relaunch the slip lost its "Emails
    /// checked: 112 · read in full: 111" while the findings came back (the rating of 2026-11-23).
    static let lastSearchKey = "inbox_last_search"

    static func savedStats(defaults: UserDefaults = .standard) -> ScanStats? {
        defaults.data(forKey: lastSearchKey).flatMap { try? JSONDecoder().decode(ScanStats.self, from: $0) }
    }

    static func saveStats(_ stats: ScanStats?, defaults: UserDefaults = .standard) {
        if let stats, let data = try? JSONEncoder().encode(stats) {
            defaults.set(data, forKey: lastSearchKey)
        } else {
            defaults.removeObject(forKey: lastSearchKey)
        }
    }
}
