import Foundation

/// What Pausely has already done for someone, said where Pro is offered: the money their
/// cancellations have kept so far (the Savings Receipt's "Kept since you cancelled"), beside what
/// Pro costs a year as the App Store prices it. Pure.
enum DeliveredValue {

    /// "Pausely has kept you {amount} so far. Pro is {yearly price} a year." Only once something has
    /// been kept, and only with the App Store's own yearly price; otherwise nil and the paywall says
    /// what it said before.
    static func paywallLine(savedSoFar: Decimal, savedText: String, yearlyPrice: String?) -> String? {
        guard savedSoFar > 0, let yearlyPrice, !yearlyPrice.isEmpty, yearlyPrice != "…" else { return nil }
        return L10n.string("Pausely has kept you \(savedText) so far. Pro is \(yearlyPrice) a year.")
    }
}
