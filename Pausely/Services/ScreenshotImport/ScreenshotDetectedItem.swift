import Foundation

/// What the parser hands the review (`ScreenshotParser`): one row and why it may not be what it seems.
extension ScreenshotParser {

    /// One subscription candidate read from one or more screenshots.
    struct DetectedItem: Identifiable, Equatable, Sendable {
        /// The row's own: a row the person renames on the review is given another (`ScreenshotRowEdit`).
        var id: String
        var name: String
        var category: String
        var amount: Decimal?
        var currency: String
        var frequency: BillingFrequency
        var renewalDate: Date?
        var trialEndsAt: Date?
        var isCancelled: Bool
        var paymentMethod: String? = nil
        /// Why the row may not be what it seems; such a row is shown but not ticked.
        var doubt: Doubt? = nil
        /// No billing period was read from the screenshot nor found in the days between its charges: monthly is a guess.
        var periodAssumed = false
        /// The amount had no currency of its own (a bare number, or a bare "$"): the reader's currency was taken.
        var currencyAssumed = false
        /// The days a bank's rows show this charge on, each once: how often it repeats is read from the gaps.
        var seenOn: [Date] = []
        /// The name is a service the catalog knows. Only such a row, with a price, starts ticked (R20).
        var knownService = false
        /// True when the subscription is explicitly listed in a free trial.
        var isTrial: Bool { trialEndsAt != nil }

        func tallyLine() -> TallyLine? {
            guard let amount, amount > 0 else { return nil }
            return TallyLine(
                name: name,
                category: category,
                amount: amount,
                currency: currency,
                isConfirmed: true,
                frequency: frequency,
                anchor: renewalDate,
                trialEndsAt: trialEndsAt,
                paymentMethod: paymentMethod
            )
        }
    }

    /// Why a row read from a screenshot is not taken as a subscription without the person's tick.
    enum Doubt: Equatable, Sendable {
        /// Outside a list of subscriptions or recurring payments, a charge with nothing saying it repeats.
        case mayNotRepeat
        /// "Every 4 weeks" is thirteen charges a year, which no billing period here holds: kept as monthly.
        case everyFourWeeks
        /// "Every 2 months": no billing period holds it, so half the charge is counted each month.
        case everyTwoMonths
        /// Rent, insurance, energy: a recurring bill, not a subscription, so not ticked for the person.
        case aBill
    }
}
