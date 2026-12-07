import XCTest
@testable import Pausely

/// The Subscriptions list: which group each subscription lands in, and A–Z ordering inside every group.
final class SubscriptionGroupsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }()
    private let english = Locale(identifier: "en_US")

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func sub(_ name: String, _ amount: String = "10.00", anchor: Date? = nil,
                     status: SubscriptionStatus = .active, id: UUID = UUID()) -> Subscription {
        Subscription(id: id, name: name, amount: Decimal(string: amount)!, currency: "USD",
                     nextBillingDate: anchor, status: status)
    }

    func testEachSubscriptionLandsInTheRightGroup() {
        let decide = sub("Decide", anchor: day(2026, 11, 12))
        let cancelledPending = sub("Cancelled Pending", anchor: day(2026, 11, 12), status: .cancelled)
        let cases: [(Subscription, SubscriptionGroups.Group)] = [
            (decide, .decide),
            (sub("Soon", anchor: day(2026, 11, 17)), .active),
            (sub("Later", anchor: day(2027, 3, 1)), .active),
            (sub("Undated"), .active),
            (sub("Trial", anchor: day(2026, 11, 18), status: .trial), .active),
            (sub("Gone", anchor: day(2026, 11, 12), status: .cancelled), .cancelled),
            (cancelledPending, .cancelled),
        ]
        for (subscription, expected) in cases {
            XCTAssertEqual(SubscriptionGroups.group(for: subscription, pending: [decide.id, cancelledPending.id]),
                           expected, subscription.name)
        }
    }

    func testSectionsAreInDisplayOrderAlphabeticalAndEmptyOnesAreLeftOut() {
        let decideZ = sub("YouTube Premium", anchor: day(2026, 11, 11))
        let decideA = sub("Apple One", anchor: day(2026, 11, 12))
        let sections = SubscriptionGroups.sections([
            sub("Spotify", "10.99", anchor: day(2026, 11, 11)),
            sub("Adobe Creative Cloud", "54.99", anchor: nil),
            sub("Netflix", "15.99", anchor: day(2026, 11, 25)),
            sub("Hulu", "18.99", status: .cancelled),
            sub("Audible", "14.95", status: .cancelled),
            decideZ,
            decideA,
        ], pending: [decideZ.id, decideA.id], locale: english)

        XCTAssertEqual(sections.map(\.group), [.decide, .active, .cancelled])
        XCTAssertEqual(sections[0].subscriptions.map(\.name), ["Apple One", "YouTube Premium"])
        XCTAssertEqual(sections[1].subscriptions.map(\.name), ["Adobe Creative Cloud", "Netflix", "Spotify"])
        XCTAssertEqual(sections[2].subscriptions.map(\.name), ["Audible", "Hulu"])

        let activeOnly = SubscriptionGroups.sections([
            sub("Spotify"),
            sub("Apple Music"),
        ], pending: [], locale: english)
        XCTAssertEqual(activeOnly.map(\.group), [.active])
        XCTAssertEqual(activeOnly[0].subscriptions.map(\.name), ["Apple Music", "Spotify"])
    }

    func testAPendingDecisionOutranksActive() {
        let netflix = sub("Netflix", anchor: day(2026, 11, 11))
        let without = SubscriptionGroups.sections([netflix], pending: [], locale: english)
        let with = SubscriptionGroups.sections([netflix], pending: [netflix.id], locale: english)
        XCTAssertEqual(without.map(\.group), [.active])
        XCTAssertEqual(with.map(\.group), [.decide])
    }

    func testAlphabeticalOrderHandlesCaseDiacriticsNumbersWhitespaceAndTies() {
        let idEarly = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let idLate = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let sections = SubscriptionGroups.sections([
            sub("YouTube", "14.00"),
            sub("iCloud+", "2.99"),
            sub("Hulu", "18.99"),
            sub("Éclair TV", "5.00"),
            sub("Ebay Plus", "9.99"),
            sub("Service 10", "10.00"),
            sub("Service 2", "10.00"),
            sub("  Netflix", "15.99"),
            sub("Apple One", "32.95", id: idLate),
            sub("Apple One", "19.95", id: idEarly),
            sub("1Password", "3.00"),
        ], pending: [], locale: english)

        XCTAssertEqual(sections.map(\.group), [.active])
        XCTAssertEqual(sections[0].subscriptions.map(\.name), [
            "1Password",
            "Apple One",
            "Apple One",
            "Ebay Plus",
            "Éclair TV",
            "Hulu",
            "iCloud+",
            "  Netflix",
            "Service 2",
            "Service 10",
            "YouTube",
        ])
        let appleIDs = sections[0].subscriptions.filter { $0.name == "Apple One" }.map(\.id)
        XCTAssertEqual(appleIDs, [idEarly, idLate], "identical names break ties deterministically by id")
    }

    func testHighestTotalOrderRanksConvertedMonthlySpendDescendingWithAlphabeticalTieBreaker() {
        let rates = CurrencyRates(perUSD: ["JPY": 150, "EUR": Decimal(string: "0.5")!])
        let yen = Subscription(name: "Yen", amount: 1_500, currency: "JPY", billingFrequency: .monthly)      // $10
        let dollars = Subscription(name: "Dollars", amount: 50, currency: "USD", billingFrequency: .monthly) // $50
        let alphaTie = Subscription(name: "Alpha", amount: 40, currency: "USD", billingFrequency: .monthly)  // $40
        let euros = Subscription(name: "Euros", amount: 20, currency: "EUR", billingFrequency: .monthly)     // $40
        let unknown = Subscription(name: "No rate", amount: 9_999, currency: "ZZZ", billingFrequency: .monthly)

        let sections = SubscriptionGroups.sections([yen, unknown, euros, dollars, alphaTie],
                                                   pending: [], order: .highestTotal,
                                                   currency: "USD", rates: rates, locale: english)
        XCTAssertEqual(sections.map(\.group), [.active])
        XCTAssertEqual(sections[0].subscriptions.map(\.name), ["Dollars", "Alpha", "Euros", "Yen", "No rate"])
    }

    /// By cost lists by spend at first and A–Z on asking, inside the same groups; every other plain list
    /// is A–Z (the owner, 2026-12-06: "When you filter by cost it needs to sort the list alpha or by spend").
    func testByCostListsBySpendAtFirstAndByNameOnAsking() {
        XCTAssertEqual(SubscriptionListMode.defaultCostSort, .highestTotal, "by spend at first")
        XCTAssertEqual(SubscriptionListMode.byCost.rowOrder(costSort: .highestTotal), .highestTotal)
        XCTAssertEqual(SubscriptionListMode.byCost.rowOrder(costSort: .alphabetical), .alphabetical)
        XCTAssertEqual(SubscriptionListMode.alphabetical.rowOrder(costSort: .highestTotal), .alphabetical,
                       "the A–Z list stays A–Z whatever By cost was left on")

        let list = [sub("Peloton", "44.00"), sub("Cancelled Gym", "60.00", status: .cancelled), sub("ChatGPT Plus", "20.00"),
                    sub("Netflix", "15.99")]
        let rates = CurrencyRates(perUSD: [:])
        let bySpend = SubscriptionGroups.sections(list, pending: [], order: SubscriptionListMode.byCost.rowOrder(costSort: .highestTotal),
                                                  currency: "USD", rates: rates, locale: english)
        let byName = SubscriptionGroups.sections(list, pending: [], order: SubscriptionListMode.byCost.rowOrder(costSort: .alphabetical),
                                                 currency: "USD", rates: rates, locale: english)
        XCTAssertEqual(bySpend.map(\.group), byName.map(\.group), "the same groups either way")
        XCTAssertEqual(bySpend.first?.subscriptions.map(\.name), ["Peloton", "ChatGPT Plus", "Netflix"])
        XCTAssertEqual(byName.first?.subscriptions.map(\.name), ["ChatGPT Plus", "Netflix", "Peloton"])
    }
}
