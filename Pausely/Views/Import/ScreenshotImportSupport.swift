import Foundation

/// The screenshot importer's decisions, kept out of its views so each one is tested: which rows look like
/// subscriptions and which are other charges, what a row says, which rows start ticked, what is sent to the
/// list, and the paywall's view of what is waiting.
enum ScreenshotImportSupport {
    typealias Item = ScreenshotParser.DetectedItem

    // MARK: - Likely subscriptions and other charges

    /// A row that looks like a subscription: nothing in doubt, or only how often it is counted. A charge with
    /// nothing saying it repeats, and a bill, are other charges.
    static func isLikely(_ item: Item) -> Bool {
        switch item.doubt {
        case nil, .everyFourWeeks, .everyTwoMonths: true
        case .mayNotRepeat, .aBill: false
        }
    }

    /// R20: a row on the first slip that starts ticked: a service the catalog knows, with a price. A name the catalog
    /// does not know is never ticked for the person, even on a list of recurring payments: they tick what is theirs.
    static func readyToTick(_ item: Item) -> Bool {
        isLikely(item) && item.knownService && (item.amount ?? 0) > 0
    }

    /// The review's title counts the rows that look like subscriptions, never the shop purchases beside them. When some
    /// of them are not ticked (names the catalog does not know start unticked), it says how many were read and asks the
    /// person to choose: a count of subscriptions would claim what nobody has decided. `tickedCount` is the rows ticked
    /// on the screen now, so the title follows the person's ticks.
    static func reviewTitle(likelyCount: Int, tickedCount: Int? = nil) -> String {
        if likelyCount > 0, let tickedCount, tickedCount < likelyCount {
            return likelyCount == 1 ? L10n.string("Found 1. Select it if it is yours.")
                : L10n.string("Found \(likelyCount). Select the ones that are yours.")
        }
        switch likelyCount {
        case 0: return L10n.string("No active subscriptions found")
        case 1: return L10n.string("Found 1 subscription")
        default: return L10n.string("Found \(likelyCount) subscriptions")
        }
    }

    // MARK: - A row against the list

    /// The subscription already on the list under a row's name: the name as the person corrected it, when they did.
    static func listed(_ item: Item, in subscriptions: [Subscription]) -> Subscription? {
        subscriptions.charging.first { ServiceName.same($0.name, item.name) }
    }

    /// The row as it is decided against the subscription already on the list: a period Pausely only assumed
    /// (a bank row never says how often) is the listed subscription's own, for every decision and every word.
    static func decided(_ item: Item, against existing: Subscription?) -> Item {
        guard let existing, item.periodAssumed else { return item }
        var decided = item
        decided.frequency = existing.billingFrequency
        return decided
    }

    static func canFillDate(existing: Subscription, item: Item) -> Bool {
        let item = decided(item, against: existing)
        return existing.nextBillingDate == nil && item.renewalDate != nil && existing.billingFrequency == item.frequency
    }

    static func canUpdatePrice(existing: Subscription, item: Item) -> Bool {
        let item = decided(item, against: existing)
        guard let amount = item.amount, amount > 0 else { return false }
        let sameCurrency = MoneyFormat.normalizedCode(existing.currency) == MoneyFormat.normalizedCode(item.currency)
        let sameCycle = existing.billingFrequency == item.frequency
        let sameAmount = AmountText.rounded(existing.amount, currency: existing.currency) == AmountText.rounded(amount, currency: item.currency)
        return !(sameCurrency && sameCycle && sameAmount)
    }

    /// Compares annualized cost in the existing subscription's currency so switching monthly→yearly
    /// savings or foreign currencies never paints a cheaper plan red as a price hike.
    static func isPriceIncrease(existing: Subscription, item: Item, rates: CurrencyRates) -> Bool {
        let item = decided(item, against: existing)
        guard let amount = item.amount, amount > 0 else { return false }
        let itemAnnual = Subscription(name: item.name, category: item.category, amount: amount,
                                      currency: item.currency, billingFrequency: item.frequency).annualCost
        guard let convertedAnnual = rates.convert(itemAnnual, from: item.currency, to: existing.currency) else { return false }
        return convertedAnnual > existing.annualCost
    }

    /// Whether a row starts ticked. Never a cancelled row, a row with no price, a name the catalog does not know (R20),
    /// a charge with nothing saying it repeats, a bill, or one kept for later. A row already on the list only when it adds something; a new price
    /// only when its currency was read from the screenshot or is the listed one's (a bare "$" taken as the reader's
    /// own may be another dollar). `existing` is nil when the rows go to the first-run slip.
    static func startsTicked(_ item: Item, existing: Subscription?, keptForLater: Bool) -> Bool {
        guard !item.isCancelled, let amount = item.amount, amount > 0, readyToTick(item), !keptForLater else { return false }
        guard let existing else { return true }
        let updatesPrice = canUpdatePrice(existing: existing, item: item)
        guard canFillDate(existing: existing, item: item) || updatesPrice else { return false }
        return !updatesPrice || !item.currencyAssumed
            || MoneyFormat.normalizedCode(existing.currency) == MoneyFormat.normalizedCode(item.currency)
    }

    /// The line sent to the list for a row. A period Pausely only assumed goes as no period at all: a subscription
    /// already listed keeps its own (`TallyImporter.add`), and a new one is monthly.
    static func tallyLine(for item: Item, existing: Subscription?) -> TallyLine? {
        guard var line = item.tallyLine() else { return nil }
        if item.periodAssumed, existing != nil { line.frequency = nil }
        return line
    }

    // MARK: - A row of Apple's list without its price

    /// R21 (2026-12-06): Apple's list of subscriptions may show a row with its name, plan and renewal but no price. The
    /// row is kept, and given the usual price from the price book when the book has exactly one for the person's
    /// currency and region at the row's period: the only plan, or the one the service's page marks as usual (for a
    /// period read from the screenshot, the one plan at that period). Otherwise it waits for the person, whose editor
    /// offers the plans. Only Apple's rows, and never one under "Expired" or "Inactive". Nothing but the price changes,
    /// so `withoutUsualPrices` gives the row back as it was read.
    static func withUsualPrices(_ items: [Item], region: String?, rates: CurrencyRates, now: Date = Date(),
                                book: PriceBook = .shipped) -> [Item] {
        items.map { item in
            guard item.amount == nil, !item.isCancelled, item.paymentMethod == "Apple",
                  let suggestion = PriceAdvice.suggestion(forServiceNamed: item.name, currency: item.currency, region: region,
                                                          book: book, rates: rates, now: now),
                  suggestion.kind == .exact else { return item }
            let atPeriod = suggestion.choices.filter { $0.frequency == item.frequency }
            let plan = suggestion.prefill.flatMap { $0.frequency == item.frequency ? $0 : nil }
                ?? (!item.periodAssumed && atPeriod.count == 1 ? atPeriod.first : nil)
            guard let plan else { return item }
            var filled = item
            filled.amount = plan.amount
            filled.usualPriceSite = suggestion.market.sourceSite
            return filled
        }
    }

    /// The rows as they were read, before a scan is merged into them: a usual price gives way to one a later screenshot
    /// shows.
    static func withoutUsualPrices(_ items: [Item]) -> [Item] {
        items.map { item in
            guard item.usualPriceSite != nil else { return item }
            var read = item
            read.amount = nil
            read.usualPriceSite = nil
            return read
        }
    }

    /// A scan merged into the rows already on the review, then usual prices filled where the screenshots showed none.
    /// Returns the rows and the ids that are new or newly eligible (`ScreenshotParser.mergeBatch`).
    static func merged(_ parsed: [Item], into rows: [Item], currency: String, region: String?, rates: CurrencyRates,
                       now: Date = Date(), book: PriceBook = .shipped) -> (rows: [Item], added: Set<String>) {
        var combined = withoutUsualPrices(rows)
        let added = ScreenshotParser.mergeBatch(parsed, into: &combined, defaultCurrency: currency, rates: rates)
        return (withUsualPrices(combined, region: region, rates: rates, now: now, book: book), added)
    }

    // MARK: - What a row says

    /// Whether a row's price says how often: not for an unticked row under "Other charges" whose period nobody read
    /// (one tank of petrol is not "$48.20/mo"). Ticking it shows the period, because that is what ticking will do.
    static func showsPeriod(_ item: Item, otherCharge: Bool, ticked: Bool) -> Bool {
        !(otherCharge && !ticked && item.periodAssumed)
    }

    /// The facts under a row, in this order: when (or the charges it was seen on) · a price change · where it stands
    /// on the list · a doubt · "Counted as monthly" when the period is a guess and the price shows one. Under "Other
    /// charges" (`otherCharge`) a day reads "Charged …" and the doubt that the heading already says is left out, except
    /// in the row's spoken summary (`spoken`).
    static func detailLine(for item: Item, existing: Subscription?, fillsDate: Bool, updatesPrice: Bool,
                           keptForLater: Bool, otherCharge: Bool = false, ticked: Bool = true, spoken: Bool = false,
                           now: Date = Date()) -> String? {
        let item = decided(item, against: existing)
        var parts: [String] = []
        let seen = item.seenOn.sorted()
        let charged = { (day: Date) in
            otherCharge ? L10n.string("Charged \(L10n.day(day))") : L10n.string("Last charged \(L10n.day(day))")
        }
        if item.isTrial, let trial = item.trialEndsAt {
            parts.append(L10n.string("Trial ends \(L10n.day(trial))"))
        } else if seen.count == 2 {
            parts.append(L10n.string("Charged \(L10n.day(seen[0])) and \(L10n.day(seen[1]))"))
        } else if seen.count > 2, let last = seen.last {
            parts.append(L10n.string("Charged \(seen.count) times, last \(L10n.day(last))"))
        } else if let day = seen.first {
            // A bank row's day is the day it was charged, today's too: never a renewal still to come.
            parts.append(charged(day))
        } else if let renewal = item.renewalDate {
            parts.append(renewal < Calendar.billing.startOfDay(for: now) ? charged(renewal) : L10n.string("Renews \(L10n.day(renewal))"))
        }
        // A price the screenshot did not show: where the usual one comes from, so the person checks it.
        if let site = item.usualPriceSite { parts.append(L10n.string("Usual price on \(site)")) }
        if updatesPrice, let old = existing, let newAmount = item.amount {
            let from = old.billingFrequency == item.frequency
                ? MoneyFormat.string(old.amount, old.currency, locale: L10n.locale)
                : old.billingFrequency.pricedShort(MoneyFormat.string(old.amount, old.currency, locale: L10n.locale))
            let to = old.billingFrequency == item.frequency
                ? MoneyFormat.string(newAmount, item.currency, locale: L10n.locale)
                : item.frequency.pricedShort(MoneyFormat.string(newAmount, item.currency, locale: L10n.locale))
            parts.append(L10n.string("Price changed: \(from) → \(to)"))
        }
        if fillsDate {
            parts.append(L10n.string("Adds renewal date"))
        } else if existing != nil && !updatesPrice {
            parts.append(L10n.string("Already on your list"))
        } else if keptForLater {
            parts.append(L10n.string("Kept for later"))
        }
        switch item.doubt {
        case .mayNotRepeat: if !otherCharge || spoken { parts.append(L10n.string("Nothing here says it repeats")) }
        case .everyFourWeeks: parts.append(L10n.string("Charged every 4 weeks, counted as monthly"))
        case .everyTwoMonths: parts.append(L10n.string("Charged every 2 months, counted as half each month"))
        case .aBill: parts.append(L10n.string("A bill rather than a subscription"))
        case nil: break
        }
        // Not on a row with no price yet (Apple's list may show none): nothing is counted until it has one.
        if item.periodAssumed, item.amount != nil, existing == nil, item.usualPriceSite == nil,
           showsPeriod(item, otherCharge: otherCharge, ticked: ticked) {
            parts.append(L10n.string("Counted as monthly"))
        }
        return parts.isEmpty ? nil : L10n.breakingAfterDots(parts.joined(separator: " · "))
    }

    /// What VoiceOver reads for a row: its name, its price (with a period only when the row shows one), and every
    /// fact under it.
    static func rowSummary(_ item: Item, existing: Subscription?, fillsDate: Bool, updatesPrice: Bool, keptForLater: Bool,
                           otherCharge: Bool = false, ticked: Bool = true) -> String {
        let shown = decided(item, against: existing)
        var parts = [item.name]
        if let amount = shown.amount {
            let price = MoneyFormat.string(amount, shown.currency, locale: L10n.locale)
            parts.append(showsPeriod(item, otherCharge: otherCharge, ticked: ticked) ? shown.frequency.priced(price) : price)
        } else {
            parts.append(L10n.string("No price found"))
        }
        if let detail = detailLine(for: item, existing: existing, fillsDate: fillsDate, updatesPrice: updatesPrice,
                                   keptForLater: keptForLater, otherCharge: otherCharge, ticked: ticked, spoken: true) {
            parts.append(detail)
        }
        return parts.joined(separator: ", ")
    }

    static func reviewPrimaryTitle(isAdding: Bool, isForTally: Bool, chosen: [Item],
                                   existingFor: (Item) -> Subscription?) -> String {
        if isAdding { return L10n.string("Adding…") }
        if isForTally {
            return chosen.count == 1 ? L10n.string("Add 1 to my slip") : L10n.string("Add \(chosen.count) to my slip")
        }
        let newCount = chosen.filter { existingFor($0) == nil }.count
        let dateFills = chosen.filter { item in
            existingFor(item).map { canFillDate(existing: $0, item: item) } ?? false
        }.count
        let priceUpdates = chosen.filter { item in
            existingFor(item).map { canUpdatePrice(existing: $0, item: item) } ?? false
        }.count
        if newCount == 0 {
            if priceUpdates > 0 && dateFills == 0 {
                return priceUpdates == 1 ? L10n.string("Update 1 price") : L10n.string("Update \(priceUpdates) prices")
            }
            if dateFills > 0 && priceUpdates == 0 {
                return dateFills == 1 ? L10n.string("Update 1 renewal date") : L10n.string("Update \(dateFills) renewal dates")
            }
            if dateFills > 0 || priceUpdates > 0 {
                return chosen.count == 1 ? L10n.string("Update 1 subscription") : L10n.string("Update \(chosen.count) subscriptions")
            }
        }
        let updates = chosen.count - newCount
        if newCount > 0 && updates > 0 {
            return L10n.string("Add \(newCount) & update \(updates)")
        }
        return L10n.string("Add \(chosen.count) to my list")
    }

    /// The page when no picked image could be read: titled as that, not as an image read and found empty.
    struct UnreadablePage: Equatable {
        let title: String
        let body: String
    }

    static func unreadablePage(failed: Int, total: Int) -> UnreadablePage? {
        guard failed > 0, failed == total else { return nil }
        return failed == 1
            ? UnreadablePage(title: L10n.string("Couldn't read that image"),
                             body: L10n.string("Check that the photo is downloaded to this iPhone, then try again."))
            : UnreadablePage(title: L10n.string("Couldn't read those images"),
                             body: L10n.string("Check that the photos are downloaded to this iPhone, then try again."))
    }

    /// The review's note when some images were not read: the rows come from the others, or from an earlier batch.
    static func unreadableNote(failed: Int) -> String? {
        guard failed > 0 else { return nil }
        return failed == 1
            ? L10n.string("1 image couldn't be read and was skipped.")
            : L10n.string("\(failed) images couldn't be read and were skipped.")
    }

    /// Whether a scan added nothing: the list after it is the list before, row for row (the same rows, amounts, dates, doubts
    /// and sightings). A new row, a new price, or a second sighting that moves a row is something.
    static func addsNothing(before: [Item], after: [Item]) -> Bool {
        before.sorted { $0.id < $1.id } == after.sorted { $0.id < $1.id }
    }

    static func nothingNewNote(images: Int) -> String {
        images == 1 ? L10n.string("Nothing new in that screenshot.") : L10n.string("Nothing new in those screenshots.")
    }

    /// Whether an import used the free plan's one screenshot import: only when it put something on the slip or the list
    /// (added, kept waiting for room, a date or a price filled). Reading a screenshot is free, and so is an import that
    /// added nothing: closed without adding, or the free-limit picker left without choosing (2026-12-06; until then a
    /// scan that found a subscription used it, whether or not anything was added).
    static func usesFreeImport(_ outcome: TallyImporter.Outcome) -> Bool {
        !outcome.added.isEmpty || !outcome.waiting.isEmpty || !outcome.datesFilled.isEmpty || !outcome.pricesUpdated.isEmpty
    }

    // MARK: - The paywall

    static func paywallContext(trigger: ProFeature,
                               chosenItems: [Item],
                               existingCharging: [Subscription],
                               outcome: TallyImporter.Outcome?,
                               displayCurrency: String,
                               rates: CurrencyRates,
                               screenshotLimitReached: Bool = false) -> PaywallContext {
        guard trigger == .unlimitedSubscriptions, outcome == nil else {
            return PaywallContext(trigger: trigger, screenshotLimitReached: screenshotLimitReached)
        }
        let newLines = chosenItems.compactMap { $0.tallyLine() }.filter { line in
            !existingCharging.contains { ServiceName.same($0.name, line.name) }
        }
        let room = FreeTier.room(in: existingCharging)
        let ranked = newLines.sorted {
            (rates.convert($0.yearlyCost, from: $0.currency, to: displayCurrency) ?? -1)
                > (rates.convert($1.yearlyCost, from: $1.currency, to: displayCurrency) ?? -1)
        }
        let overflow = Array(ranked.dropFirst(room))
        return PaywallContext(
            trigger: .unlimitedSubscriptions,
            pendingWaitingLines: overflow,
            pendingTotalCount: existingCharging.count + newLines.count,
            pendingCurrency: displayCurrency
        )
    }

    static func promotedOutcome(_ current: TallyImporter.Outcome) -> TallyImporter.Outcome {
        TallyImporter.Outcome(
            added: current.added + current.waiting,
            waiting: [],
            alreadyListed: current.alreadyListed,
            datesFilled: current.datesFilled,
            pricesUpdated: current.pricesUpdated
        )
    }
}
