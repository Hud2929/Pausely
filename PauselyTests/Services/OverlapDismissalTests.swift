import XCTest
@testable import Pausely

@MainActor
final class OverlapDismissalTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "OverlapDismissalTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testVPNAndAlarmMonitoringNeverOverlapEvenUnderSecurityCategory() {
        let vpn = Subscription(name: "NordVPN", category: "Security", amount: 11.99, currency: "USD")
        let alarm = Subscription(name: "ADT Alarm Monitoring", category: "Security", amount: 39.99, currency: "USD")
        let passwordMgr = Subscription(name: "1Password", category: "Security", amount: 2.99, currency: "USD")
        let antivirus = Subscription(name: "Malwarebytes", category: "Security", amount: 4.99, currency: "USD")

        XCTAssertEqual(OverlapDetector.cluster(for: vpn), .vpn)
        XCTAssertEqual(OverlapDetector.cluster(for: alarm), .homeSecurity)
        XCTAssertEqual(OverlapDetector.cluster(for: passwordMgr), .passwordManager)
        XCTAssertEqual(OverlapDetector.cluster(for: antivirus), .antivirus)

        let groups = OverlapDetector.groups(in: [vpn, alarm, passwordMgr, antivirus],
                                            currency: "USD", rates: .fallback)
        XCTAssertTrue(groups.isEmpty, "distinct security tools must not false-overlap")
    }

    func testTwoVPNsAndTwoHomeSecurityServicesEachFormTheirOwnCluster() {
        let nord = Subscription(name: "NordVPN", category: "Security", amount: 11.99, currency: "USD")
        let mullvad = Subscription(name: "Mullvad", category: "Security", amount: 5.50, currency: "USD")
        let ring = Subscription(name: "Ring Alarm", category: "Security", amount: 20.00, currency: "USD")
        let adt = Subscription(name: "ADT Monitoring", category: "Security", amount: 35.00, currency: "USD")

        let groups = OverlapDetector.groups(in: [nord, mullvad, ring, adt], currency: "USD", rates: .fallback)
        XCTAssertEqual(Set(groups.map(\.cluster)), [.vpn, .homeSecurity])
    }

    func testMeditationAndGymDoNotOverlap() {
        let calm = Subscription(name: "Calm", category: "Health & Fitness", amount: 6.99, currency: "USD")
        let gym = Subscription(name: "Planet Fitness", category: "Health & Fitness", amount: 24.99, currency: "USD")
        XCTAssertEqual(OverlapDetector.cluster(for: calm), .meditation)
        XCTAssertEqual(OverlapDetector.cluster(for: gym), .fitness)
        XCTAssertTrue(OverlapDetector.groups(in: [calm, gym], currency: "USD", rates: .fallback).isEmpty)
    }

    func testUserCanExcludeIndividualItemsFromMultipleClaudeAccounts() {
        let store = OverlapDismissalStore(defaults: defaults)
        let personal = Subscription(name: "Claude Personal", category: "AI Tools", amount: 20, currency: "USD")
        let work = Subscription(name: "Claude Work", category: "AI Tools", amount: 20, currency: "USD")
        let team = Subscription(name: "Claude Team", category: "AI Tools", amount: 30, currency: "USD")
        let all = [personal, work, team]

        var groups = OverlapDetector.groups(in: all, currency: "USD", rates: .fallback, excluded: store.dismissedKeys)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].subscriptions.count, 3)
        XCTAssertEqual(groups[0].monthlyTotal, 70)

        // Mark Work account as not overlapping -> Personal + Team remain grouped ($50/mo).
        store.exclude(subscriptionId: work.id, from: .aiAssistants)
        groups = OverlapDetector.groups(in: all, currency: "USD", rates: .fallback, excluded: store.dismissedKeys)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].subscriptions.map(\.id)), [personal.id, team.id])
        XCTAssertEqual(groups[0].monthlyTotal, 50)

        // Persists across reloads.
        let reloaded = OverlapDismissalStore(defaults: defaults)
        XCTAssertEqual(reloaded.dismissedKeys, store.dismissedKeys)

        // Mark Team as not overlapping too -> only 1 left, so overlap group disappears cleanly.
        store.exclude(subscriptionId: team.id, from: .aiAssistants)
        groups = OverlapDetector.groups(in: all, currency: "USD", rates: .fallback, excluded: store.dismissedKeys)
        XCTAssertTrue(groups.isEmpty)

        // Restore brings all 3 back.
        store.restoreAll()
        groups = OverlapDetector.groups(in: all, currency: "USD", rates: .fallback, excluded: store.dismissedKeys)
        XCTAssertEqual(groups.first?.subscriptions.count, 3)
    }

    func testBusinessToolsOnlyOverlapWithinSameFunctionalCluster() {
        let shopify = Subscription(name: "Shopify", category: "Business", amount: 39, currency: "USD")
        let gusto = Subscription(name: "Gusto", category: "Business", amount: 46, currency: "USD")
        let hubspot = Subscription(name: "HubSpot", category: "Business", amount: 50, currency: "USD")
        let salesforce = Subscription(name: "Salesforce", category: "Business", amount: 75, currency: "USD")
        let xero = Subscription(name: "Xero", category: "Business", amount: 42, currency: "USD")
        let vanta = Subscription(name: "Vanta", category: "Business", amount: 200, currency: "USD")

        // Distinct business tools (Shopify + Gusto + HubSpot + Vanta) must NEVER false-overlap.
        let distinct = OverlapDetector.groups(in: [shopify, gusto, hubspot, vanta], currency: "USD", rates: .fallback)
        XCTAssertTrue(distinct.isEmpty)

        // Genuine business overlaps (CRM: HubSpot+Salesforce, Accounting/Payroll: Gusto+Xero) ARE grouped.
        let overlapping = OverlapDetector.groups(in: [shopify, gusto, hubspot, salesforce, xero, vanta],
                                                 currency: "USD", rates: .fallback)
        XCTAssertEqual(Set(overlapping.map(\.cluster)), [.crm, .accounting])
    }
}
