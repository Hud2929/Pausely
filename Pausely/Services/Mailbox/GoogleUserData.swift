import Foundation

/// Which findings rest on mail read through Google's own sign-in (the Gmail API). Google's Limited Use
/// rules cover that data, so what such a finding becomes on the list is marked
/// (`Subscription.googleUserData`) and never counted in the anonymous spending comparison.
///
/// A finding is traced through every receipt of its merchant (charges, trial and price notices,
/// cancellations), as the engine grouped them. A receipt saved before inboxes were tracked, or a finding
/// with no receipt left to trace, counts as Google's whenever a Gmail inbox is connected: a mark too many
/// only leaves one row out of the comparison, a mark too few would break Google's rules.
enum GoogleUserData {
    /// The lines to import from these findings, each marked when it rests on mail read through the Gmail API.
    static func lines(for findings: [FoundSubscription], accounts: [MailboxAccount], catalog: MerchantCatalog,
                      ledger: () -> [ReceiptSignal] = { ReceiptLedger.load() }) -> [TallyLine] {
        let google = Set(accounts.filter { $0.kind == .gmail }.map(\.id))
        let receipts = google.isEmpty ? [] : ledger()
        return findings.map { found in
            var line = found.line
            line.googleUserData = marks(found, ledger: receipts, googleAccountIDs: google, catalog: catalog)
            return line
        }
    }

    /// A listed subscription given a finding's price, period or renewal day ("Use $X on your list"), marked
    /// when the finding rests on mail read through the Gmail API, as an import is. Unchanged when the
    /// finding has nothing to give it; a mark it already has is never taken away.
    static func listed(_ listed: Subscription, updatedBy found: FoundSubscription, accounts: [MailboxAccount],
                       catalog: MerchantCatalog, ledger: () -> [ReceiptSignal] = { ReceiptLedger.load() }) -> Subscription {
        var updated = FoundRow.updatedFromReceipts(listed, by: found)
        guard updated != listed else { return listed }
        if lines(for: [found], accounts: accounts, catalog: catalog, ledger: ledger).first?.googleUserData == true {
            updated.googleUserData = true
        }
        return updated
    }

    static func marks(_ found: FoundSubscription, ledger: [ReceiptSignal], googleAccountIDs: Set<String>,
                      catalog: MerchantCatalog) -> Bool {
        guard !googleAccountIDs.isEmpty else { return false }
        let key = found.proven.merchantKey
        let receipts = ledger.filter { signal in
            catalog.resolve(hint: signal.merchantHint, senderName: signal.senderName,
                            senderDomain: signal.senderDomain)?.key == key
        }
        guard !receipts.isEmpty else { return true }
        return receipts.contains { signal in
            guard let sources = signal.sources, !sources.isEmpty else { return true }
            return !googleAccountIDs.isDisjoint(with: sources)
        }
    }
}
