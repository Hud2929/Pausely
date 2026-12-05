import XCTest
@testable import Pausely

@MainActor
final class PaymentMethodStoreTests: XCTestCase {
    private let suiteName = "PaymentMethodStoreTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testRecordingMovesMostRecentlyUsedFirstAndDeduplicatesCaseInsensitively() {
        let store = PaymentMethodStore(defaults: defaults)
        store.record("Visa 4242")
        store.record("Amex Gold")
        store.record("  visa 4242 ")
        store.record("   ")
        store.record(nil)

        XCTAssertEqual(store.savedMethods, ["visa 4242", "Amex Gold"])

        let reloaded = PaymentMethodStore(defaults: defaults)
        XCTAssertEqual(reloaded.savedMethods, ["visa 4242", "Amex Gold"])

        reloaded.remove("AMEX GOLD")
        XCTAssertEqual(reloaded.savedMethods, ["visa 4242"])

        reloaded.reset()
        XCTAssertEqual(reloaded.savedMethods, [])
    }

    func testMergedSuggestionsPrioritizesSavedThenSyncedSubscriptionsThenDefaults() {
        let subs = [
            Subscription(name: "Netflix", amount: 15.99, currency: "USD", billingFrequency: .monthly, paymentMethod: "PayPal"),
            Subscription(name: "Spotify", amount: 10.99, currency: "USD", billingFrequency: .monthly, paymentMethod: "Amex Gold"),
            Subscription(name: "Apple One", amount: 32.95, currency: "USD", billingFrequency: .monthly, paymentMethod: "apple"),
        ]
        let suggestions = PaymentMethodStore.mergedSuggestions(
            saved: ["Chase 1234", "Amex Gold"],
            subscriptions: subs,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(suggestions, ["Chase 1234", "Amex Gold", "apple", "PayPal", "Google Play", "Amazon"])
    }

    func testGroupingSortsCardsAndSubscriptionsAlphabeticallyWithCurrencyConversion() {
        let rates = CurrencyRates(perUSD: ["CAD": Decimal(string: "2.0")!])
        let subs = [
            Subscription(name: "Spotify", amount: 10, currency: "USD", billingFrequency: .monthly, paymentMethod: "Visa 4242"),
            Subscription(name: "Apple Music", amount: 20, currency: "CAD", billingFrequency: .monthly, paymentMethod: "visa 4242"),
            Subscription(name: "Netflix", amount: 15, currency: "USD", billingFrequency: .monthly, paymentMethod: "Amex Gold"),
            Subscription(name: "Hulu", amount: 12, currency: "USD", billingFrequency: .monthly, status: .cancelled, paymentMethod: "Amex Gold"),
            Subscription(name: "iCloud+", amount: 3, currency: "USD", billingFrequency: .monthly, paymentMethod: nil),
        ]

        let sections = PaymentMethodGrouping.sections(for: subs, currency: "USD", rates: rates,
                                                      locale: Locale(identifier: "en_US"))
        XCTAssertEqual(sections.map(\.cardName), ["Amex Gold", "Visa 4242", nil])
        XCTAssertEqual(sections[0].subscriptions.map(\.name), ["Netflix"])
        XCTAssertEqual(sections[0].monthlyTotal, Decimal(15))
        XCTAssertFalse(sections[0].isConverted)

        XCTAssertEqual(sections[1].subscriptions.map(\.name), ["Apple Music", "Spotify"])
        XCTAssertEqual(sections[1].monthlyTotal, Decimal(20)) // $10 USD + $20 CAD ($10 USD)
        XCTAssertTrue(sections[1].isConverted)

        XCTAssertEqual(sections[2].subscriptions.map(\.name), ["iCloud+"])
        XCTAssertEqual(PaymentMethodGrouping.cardCount(in: subs), 2)

        // Highest-total order ranks Visa 4242 ($20) above Amex Gold ($15).
        let byTotal = PaymentMethodGrouping.sections(for: subs, order: .highestTotal, currency: "USD", rates: rates,
                                                     locale: Locale(identifier: "en_US"))
        XCTAssertEqual(byTotal.map(\.cardName), ["Visa 4242", "Amex Gold", nil])

        // Cycle grouping groups active subscriptions by billing frequency with A–Z order inside.
        let yearly = Subscription(name: "1Password", amount: 36, currency: "USD", billingFrequency: .yearly)
        let cycles = PaymentMethodGrouping.cycleSections(for: subs + [yearly], currency: "USD", rates: rates,
                                                         locale: Locale(identifier: "en_US"))
        XCTAssertEqual(cycles.map(\.cardName), ["Monthly", "Yearly"])
        XCTAssertEqual(cycles[0].subscriptions.map(\.name), ["Apple Music", "iCloud+", "Netflix", "Spotify"])
        XCTAssertEqual(cycles[1].subscriptions.map(\.name), ["1Password"])
    }
}
