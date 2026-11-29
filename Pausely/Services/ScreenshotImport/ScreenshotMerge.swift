import Foundation

/// One scan merged into what was read before (`ScreenshotParser`): the same charge seen again, a later price, a second
/// sighting that shows how often it repeats.
extension ScreenshotParser {
    // MARK: - Merging & Deduplication

    /// Merges one newly scanned batch into existing results without losing user edits or ticks; returns IDs
    /// that were newly added or became eligible for automatic selection (newly active, price-filled, date-filled,
    /// or second sighting clearing `.mayNotRepeat`).
    static func mergeBatch(_ incoming: [DetectedItem],
                           into list: inout [DetectedItem],
                           defaultCurrency: String? = nil,
                           rates: CurrencyRates = .fallback) -> Set<String> {
        var addedIDs: Set<String> = []
        for item in incoming {
            let beforeIdx = list.firstIndex { ServiceName.same($0.name, item.name) }
            let wasCancelled = beforeIdx.map { list[$0].isCancelled } ?? false
            let wasMayNotRepeat = beforeIdx.map { list[$0].doubt == .mayNotRepeat } ?? false
            let hadNoAmount = beforeIdx.map { list[$0].amount == nil } ?? false
            let previousAmount = beforeIdx.map { list[$0].amount } ?? nil
            let hadNoDate = beforeIdx.map { list[$0].renewalDate == nil } ?? false
            merge(item, into: &list)
            if beforeIdx == nil {
                addedIDs.insert(item.id)
            } else if let idx = beforeIdx {
                let nowEligible = (wasCancelled && !list[idx].isCancelled)
                    || (wasMayNotRepeat && list[idx].doubt != .mayNotRepeat)
                    || (hadNoAmount && list[idx].amount != nil)
                    || (previousAmount != nil && list[idx].amount != previousAmount)
                    || (hadNoDate && list[idx].renewalDate != nil)
                if nowEligible {
                    addedIDs.insert(list[idx].id)
                }
            }
        }
        if let sortCurrency = defaultCurrency ?? list.first?.currency ?? incoming.first?.currency {
            list = sortedItems(list, defaultCurrency: sortCurrency, rates: rates)
        }
        return addedIDs
    }

    /// One sighting into the list. The same charge seen again repeats only when both sightings carry their days and
    /// the days between fit a billing period (`rhythm(of:)`), which then says how often when nothing on the screen did.
    static func merge(_ incoming: DetectedItem, into list: inout [DetectedItem]) {
        if let idx = list.firstIndex(where: { ServiceName.same($0.name, incoming.name) }) {
            var existing = list[idx]
            if !existing.isCancelled && incoming.isCancelled { return }
            if existing.isCancelled && !incoming.isCancelled {
                existing.isCancelled = false
                if let amount = incoming.amount {
                    existing.amount = amount
                    existing.currency = incoming.currency
                    existing.currencyAssumed = incoming.currencyAssumed
                }
                if let renewal = incoming.renewalDate { existing.renewalDate = renewal }
                if let trial = incoming.trialEndsAt { existing.trialEndsAt = trial }
                if let method = incoming.paymentMethod { existing.paymentMethod = method }
                existing.frequency = incoming.frequency
                existing.periodAssumed = incoming.periodAssumed
                existing.doubt = incoming.doubt
                existing.seenOn = incoming.seenOn
                list[idx] = existing
                return
            }
            let sameCharge = existing.amount != nil && existing.amount == incoming.amount && existing.currency == incoming.currency
            let unknownMerchant = existing.doubt == .mayNotRepeat || incoming.doubt == .mayNotRepeat
            if existing.amount == nil, let amount = incoming.amount {
                existing.amount = amount
                existing.currency = incoming.currency
                existing.currencyAssumed = incoming.currencyAssumed
            } else if let existingDate = existing.renewalDate, let incomingDate = incoming.renewalDate,
                      incomingDate > existingDate {
                existing.renewalDate = incomingDate
                if let amount = incoming.amount {
                    existing.amount = amount
                    existing.currency = incoming.currency
                    existing.currencyAssumed = incoming.currencyAssumed
                }
            }
            if existing.renewalDate == nil, let renewal = incoming.renewalDate { existing.renewalDate = renewal }
            if existing.trialEndsAt == nil, let trial = incoming.trialEndsAt { existing.trialEndsAt = trial }
            if existing.paymentMethod == nil, let method = incoming.paymentMethod { existing.paymentMethod = method }
            // A known service's every charge counts; a shop's only at the same amount.
            let bothDated = !existing.seenOn.isEmpty && !incoming.seenOn.isEmpty
            if !unknownMerchant || sameCharge { existing.seenOn = days(existing.seenOn, incoming.seenOn) }
            let beat = bothDated ? rhythm(of: existing.seenOn, unknownMerchant: unknownMerchant) : nil
            // Two coffees on one day are not a subscription, and neither are two rows with no days: the same
            // screenshot scanned twice, or two that overlap, look exactly like a repeat.
            if existing.doubt == .mayNotRepeat, incoming.doubt != .mayNotRepeat { existing.doubt = incoming.doubt }
            else if existing.doubt == .mayNotRepeat, incoming.doubt == .mayNotRepeat, sameCharge, beat?.repeats == true {
                existing.doubt = nil
            }
            if SubscriptionCategory.matching(existing.category) == .other,
               SubscriptionCategory.matching(incoming.category) != .other {
                existing.category = SubscriptionCategory.matching(incoming.category).displayName
            }
            if existing.periodAssumed, !incoming.periodAssumed {
                existing.frequency = incoming.frequency
                existing.periodAssumed = false
            } else if existing.frequency == .monthly, incoming.frequency != .monthly, !incoming.periodAssumed {
                existing.frequency = incoming.frequency
            }
            if existing.periodAssumed, let frequency = beat?.frequency {
                existing.frequency = frequency
                existing.periodAssumed = false
            }
            list[idx] = existing
        } else {
            list.append(incoming)
        }
    }
}
