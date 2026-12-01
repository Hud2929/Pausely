import Foundation

/// The pace of a search, as the screen says it: how many messages it will open, and the minutes it has left.
extension InboxScanner {
    /// How many messages a search will open, projected from the share of the headers checked so far that
    /// looked like receipts, within the most one search reads.
    nonisolated static func projectedReads(wanted: Int, checked: Int, of total: Int) -> Int {
        guard checked > 0 else { return min(bodyBudget, max(1, total / 4)) }
        return min(bodyBudget, max(1, Int((Double(wanted) / Double(checked) * Double(total)).rounded())))
    }

    /// Whole minutes still needed at the pace so far, rounded up; nil under a minute.
    nonisolated static func minutesLeft(done: Int, total: Int, elapsed: TimeInterval) -> Int? {
        guard done > 0, total > done, elapsed > 0 else { return nil }
        let seconds = elapsed / Double(done) * Double(total - done)
        return seconds < 60 ? nil : Int((seconds / 60).rounded(.up))
    }
}
