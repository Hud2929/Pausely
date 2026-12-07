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

    /// By payment type, by spend: the group costing most a month first, and inside each group the row
    /// costing most a month first; a yearly price counts as its twelfth. Subscriptions with no payment
    /// type stay last whatever they cost (the owner, 2026-12-06: "By card ... needs sorting").
    func testByPaymentTypeBySpendRanksGroupsAndRowsByWhatTheyCostAMonth() {
        let subs = [
            Subscription(name: "Netflix", amount: Decimal(string: "15.99")!, currency: "USD", billingFrequency: .monthly, paymentMethod: "Amazon"),
            Subscription(name: "Spotify", amount: Decimal(string: "10.99")!, currency: "USD", billingFrequency: .monthly, paymentMethod: "Apple"),
            Subscription(name: "Notion", amount: 10, currency: "USD", billingFrequency: .yearly, paymentMethod: "Apple"),
            Subscription(name: "Peloton", amount: 44, currency: "USD", billingFrequency: .monthly, paymentMethod: "Google Play"),
            Subscription(name: "ChatGPT Plus", amount: 20, currency: "USD", billingFrequency: .monthly, paymentMethod: "Google Play"),
            Subscription(name: "Apple One", amount: Decimal(string: "32.95")!, currency: "USD", billingFrequency: .monthly, paymentMethod: nil),
        ]
        let english = Locale(identifier: "en_US")
        let rates = CurrencyRates(perUSD: [:])

        let byName = PaymentMethodGrouping.sections(for: subs, order: .alphabetical, currency: "USD", rates: rates, locale: english)
        XCTAssertEqual(byName.map(\.cardName), ["Amazon", "Apple", "Google Play", nil])
        XCTAssertEqual(byName[1].subscriptions.map(\.name), ["Notion", "Spotify"])
        XCTAssertEqual(byName[2].subscriptions.map(\.name), ["ChatGPT Plus", "Peloton"])

        let bySpend = PaymentMethodGrouping.sections(for: subs, order: .highestTotal, currency: "USD", rates: rates, locale: english)
        XCTAssertEqual(bySpend.map(\.cardName), ["Google Play", "Amazon", "Apple", nil], "$64, $15.99, $11.82; none set stays last")
        XCTAssertEqual(bySpend[0].subscriptions.map(\.name), ["Peloton", "ChatGPT Plus"])
        XCTAssertEqual(bySpend[2].subscriptions.map(\.name), ["Spotify", "Notion"], "$10 a year is less than $10.99 a month")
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

        // Annual vs. monthly grouping separates committed annual/quarterly plans from monthly plans
        // with exact annual & monthly totals and optional Annual-only / Monthly-only filtering.
        let yearly = Subscription(name: "1Password", category: "Security", amount: 36, currency: "USD", billingFrequency: .yearly)
        let business = Subscription(name: "Shopify", category: "Business", amount: 39, currency: "USD", billingFrequency: .monthly)
        let combined = subs + [yearly, business]

        let bothCadences = PaymentMethodGrouping.annualVsMonthlySections(for: combined, filter: .all, currency: "USD", rates: rates,
                                                                         locale: Locale(identifier: "en_US"))
        XCTAssertEqual(bothCadences.map(\.cardName), ["Annual", "Monthly"])
        XCTAssertEqual(bothCadences[0].subscriptions.map(\.name), ["1Password"])
        XCTAssertEqual(bothCadences[0].annualTotal, Decimal(36))
        XCTAssertEqual(bothCadences[1].subscriptions.map(\.name), ["Apple Music", "iCloud+", "Netflix", "Shopify", "Spotify"])

        let annualOnly = PaymentMethodGrouping.annualVsMonthlySections(for: combined, filter: .annual, currency: "USD", rates: rates,
                                                                       locale: Locale(identifier: "en_US"))
        XCTAssertEqual(annualOnly.map(\.cardName), ["Annual"])

        let monthlyOnly = PaymentMethodGrouping.annualVsMonthlySections(for: combined, filter: .monthly, currency: "USD", rates: rates,
                                                                        locale: Locale(identifier: "en_US"))
        XCTAssertEqual(monthlyOnly.map(\.cardName), ["Monthly"])

        // By category groups built-in, Business, and custom categories A–Z or By cost.
        let custom = Subscription(name: "Local Car Wash", category: "Car Care", amount: 25, currency: "USD", billingFrequency: .monthly)
        let byCategoryAZ = PaymentMethodGrouping.categorySections(for: [yearly, business, custom], order: .alphabetical,
                                                                  currency: "USD", rates: rates,
                                                                  locale: Locale(identifier: "en_US"))
        XCTAssertEqual(byCategoryAZ.map(\.cardName), ["Business", "Car Care", "Security"])

        let byCategoryCost = PaymentMethodGrouping.categorySections(for: [yearly, business, custom], order: .highestTotal,
                                                                    currency: "USD", rates: rates,
                                                                    locale: Locale(identifier: "en_US"))
        XCTAssertEqual(byCategoryCost.map(\.cardName), ["Business", "Car Care", "Security"])
    }
}
