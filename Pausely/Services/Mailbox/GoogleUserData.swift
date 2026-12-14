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
