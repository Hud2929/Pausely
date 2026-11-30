import XCTest
@testable import Pausely

/// The paywall's value line once Pausely has kept someone money: their own "kept so far", then
/// Pro's yearly App Store price. Nothing kept, or no App Store price yet, and the line is not this.
final class DeliveredValueTests: XCTestCase {

    func testSomethingKeptLeadsTheValueLine() {
        XCTAssertEqual(DeliveredValue.paywallLine(savedSoFar: Decimal(string: "62.97")!, savedText: "$62.97", yearlyPrice: "$29.99"),
                       "Pausely has kept you $62.97 so far. Pro is $29.99 a year.")
    }

    /// A receipt that converted a cancellation in another currency says so, and the line keeps the "≈".
    func testAConvertedTotalKeepsItsMark() {
        XCTAssertEqual(DeliveredValue.paywallLine(savedSoFar: 40, savedText: "≈$40.00", yearlyPrice: "$29.99"),
                       "Pausely has kept you ≈$40.00 so far. Pro is $29.99 a year.")
    }

    func testNothingKeptYetSaysNothingOfTheKind() {
        XCTAssertNil(DeliveredValue.paywallLine(savedSoFar: 0, savedText: "$0.00", yearlyPrice: "$29.99"))
        XCTAssertNil(DeliveredValue.paywallLine(savedSoFar: -5, savedText: "-$5.00", yearlyPrice: "$29.99"))
    }

    /// Prices are the App Store's: until it has answered, no sentence with a hole in it.
    func testNoYearlyPriceNoLine() {
        XCTAssertNil(DeliveredValue.paywallLine(savedSoFar: 10, savedText: "$10.00", yearlyPrice: nil))
        XCTAssertNil(DeliveredValue.paywallLine(savedSoFar: 10, savedText: "$10.00", yearlyPrice: "…"))
    }

    /// The plan picker writes the billed amount and its monthly equivalent as one text in two faces:
    /// drawn smaller in a narrow card, both shrink together and the billed amount stays the larger.
    @MainActor
    func testTheBilledAmountAndItsMonthlyEquivalentAreOneText() {
        let annual = PaywallPlanPicker.prices(billed: "$29.99/year", perMonth: "$2.50 a month")
        XCTAssertEqual(String(annual.characters), "$29.99/year\n$2.50 a month")
        XCTAssertEqual(annual.runs.count, 2, "the billed amount in its face, the month in a smaller one")
        XCTAssertEqual(PaywallPlanPicker.prices(billed: "$4.99/month", perMonth: nil).runs.count, 1)
    }
}
