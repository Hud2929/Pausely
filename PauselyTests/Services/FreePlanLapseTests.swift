import XCTest
@testable import Pausely

// When Pro ends with more than the free plan tracks, nothing is deleted: the free plan tracks five of
// the charging subscriptions and holds the rest. Held ones stay on the list and in the account and are
// left out of the totals, reminders, widgets and the rest until Pro is back or the person picks again.
// These tests were written from the description of that behaviour, not from its code.

// MARK: - Which ones are held (FreeTier.onHold, FreeTier.tracked)

@MainActor
final class FreePlanHoldTests: XCTestCase {

    /// What `yearlyCost` reports for each line made by `line(...)`.
    private var costs: [UUID: Decimal] = [:]
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// A subscription that costs `yearly` a year, as `yearlyCost` reports it. Its own price runs the other
    /// way (the dearer a year, the lower the price), so ranking by price instead of by `yearlyCost` holds
    /// the wrong ones. `day` is how many days after `start` it was added.
    private func line(_ name: String, yearly: Decimal, status: SubscriptionStatus = .active,
                      day: Int = 0, id: UUID = UUID()) -> Subscription {
        costs[id] = yearly
        return TestFactories.makeSubscription(id: id, name: name, amount: 10_000 - yearly, status: status,
                                              createdAt: start.addingTimeInterval(Double(day) * 86_400))
    }

    /// An id whose uuidString starts with the hex digit `first` and is zeros after it.
    private func uid(_ first: String) -> UUID {
        UUID(uuidString: first + "0000000-0000-0000-0000-000000000000")!
    }

    private func ids(_ names: [String], in list: [Subscription]) -> [UUID] {
        names.compactMap { name in list.first { $0.name == name }?.id }
    }

    /// The names of the ones on hold (an id that is not in the list shows as such).
    private func held(_ list: [Subscription], isPro: Bool = false, picked: [UUID] = []) -> Set<String> {
        let table = costs
        let onHold = FreeTier.onHold(in: list, isPro: isPro, picked: picked, yearlyCost: { table[$0.id] ?? 0 })
        let names = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.name) })
        return Set(onHold.map { names[$0] ?? "not in the list: \($0.uuidString)" })
    }

    private func tracked(_ list: [Subscription], isPro: Bool = false, picked: [UUID] = []) -> [String] {
        let table = costs
        return FreeTier.tracked(list, isPro: isPro, picked: picked, yearlyCost: { table[$0.id] ?? 0 }).map(\.name)
    }

    /// Eight charging, in no order of cost. A year: S1 300, S3 200, S5 150, S7 120, S6 80, S2 50, S8 30
    /// (a free trial), S4 20.
    private func eight() -> [Subscription] {
        [line("S1", yearly: 300), line("S2", yearly: 50), line("S3", yearly: 200), line("S4", yearly: 20),
         line("S5", yearly: 150), line("S6", yearly: 80), line("S7", yearly: 120), line("S8", yearly: 30, status: .trial)]
    }

    func testTheFreePlanTracksFive() {
        XCTAssertEqual(FreeTier.subscriptionLimit, 5, "every count below is written for five")
    }

    func testWithProNothingIsHeld() {
        let list = eight() + [line("Gone", yearly: 1, status: .cancelled)]
        XCTAssertEqual(held(list, isPro: true), [])
        XCTAssertEqual(held(list, isPro: true, picked: ids(["S4"], in: list)), [], "a saved choice holds nothing with Pro")
        XCTAssertEqual(tracked(list, isPro: true), list.map(\.name))
    }

    func testFiveOrFewerChargingHoldNothing() {
        let five = [line("A", yearly: 10), line("B", yearly: 20), line("C", yearly: 30, status: .trial),
                    line("D", yearly: 40), line("E", yearly: 50)]
        XCTAssertEqual(held([]), [])
        XCTAssertEqual(held(Array(five.prefix(4))), [])
        XCTAssertEqual(held(five), [])
        XCTAssertEqual(tracked(five), ["A", "B", "C", "D", "E"])

        XCTAssertEqual(held(five + [line("F", yearly: 5)]), ["F"], "one more than five: exactly one, the cheapest")
    }

    func testHowManyAreHeldIsWhatChargesBeyondFive() {
        for count in 0...12 {
            let charging = (0..<count).map { line("S\($0)", yearly: Decimal(10 * ($0 + 1))) }
            let list = charging + [line("Gone 1", yearly: 1, status: .cancelled), line("Gone 2", yearly: 9_000, status: .cancelled)]
            XCTAssertEqual(held(list).count, max(0, count - 5), "\(count) charging")
            XCTAssertEqual(held(list, isPro: true).count, 0, "\(count) charging, with Pro")
            XCTAssertEqual(tracked(list).count, min(count, 5) + 2, "\(count) charging: five at most, and the cancelled two")
        }
    }

    func testOfEightChargingTheThreeCheapestAreHeld() {
        let list = eight()
        XCTAssertEqual(held(list), ["S2", "S8", "S4"])
        XCTAssertEqual(tracked(list), ["S1", "S3", "S5", "S6", "S7"])
        XCTAssertEqual(held(list.reversed()), ["S2", "S8", "S4"], "the list's order decides nothing")
    }

    func testATieOnCostGoesToTheOlderBeforeTheId() {
        // Six at the same cost. The newest has the lowest id, so a tie broken by id first would keep it.
        let list = [line("Newest", yearly: 100, day: 10, id: uid("0")),
                    line("A", yearly: 100, day: 1, id: uid("F")),
                    line("B", yearly: 100, day: 2, id: uid("E")),
                    line("C", yearly: 100, day: 3, id: uid("D")),
                    line("D", yearly: 100, day: 4, id: uid("C")),
                    line("E", yearly: 100, day: 5, id: uid("B"))]
        XCTAssertEqual(held(list), ["Newest"])

        // Cost comes before age: the youngest is kept when it costs more.
        let mixed = [line("Young and dear", yearly: 200, day: 20)] + (1...5).map { line("Old \($0)", yearly: 100, day: $0) }
        XCTAssertEqual(held(mixed), ["Old 5"])
    }

    func testWithTheSameCostAndAgeTheLowerIdIsKept() {
        let list = ["3", "1", "7", "A", "5", "C", "2"].map { line("id \($0)", yearly: 100, day: 0, id: uid($0)) }
        XCTAssertEqual(held(list), ["id A", "id C"])
    }

    func testPicksAreTrackedFirst() {
        let list = eight()
        // The two cheapest are picked; the three dearest of the rest fill the other places.
        XCTAssertEqual(held(list, picked: ids(["S4", "S8"], in: list)), ["S7", "S6", "S2"])
        XCTAssertEqual(tracked(list, picked: ids(["S4", "S8"], in: list)), ["S1", "S3", "S4", "S5", "S8"],
                       "in the list's own order")
    }

    func testOnlyTheFirstFivePicksCountInTheirOrder() {
        let list = eight()
        // The two dearest are picked sixth and seventh.
        XCTAssertEqual(held(list, picked: ids(["S4", "S8", "S2", "S6", "S7", "S1", "S3"], in: list)), ["S1", "S3", "S5"])
        // The same picks the other way round.
        XCTAssertEqual(held(list, picked: ids(["S3", "S1", "S7", "S6", "S2", "S8", "S4"], in: list)), ["S8", "S4", "S5"])
    }

    func testAPickThatIsNotChargingOrNotOnTheListIsSkipped() {
        let list = eight() + [line("Old", yearly: 999, status: .cancelled)]
        let elsewhere = UUID()
        let old = ids(["Old"], in: list)
        XCTAssertEqual(held(list, picked: [elsewhere] + old + ids(["S4", "S8"], in: list)), ["S7", "S6", "S2"])
        // Skipped picks take none of the five: the five charging ones picked after them are the five tracked.
        XCTAssertEqual(held(list, picked: [elsewhere] + old + ids(["S4", "S8", "S2", "S6", "S7"], in: list)),
                       ["S1", "S3", "S5"])
    }

    func testACancelledOneIsNeverHeldAndTakesNoPlace() {
        let five = [line("A", yearly: 10), line("B", yearly: 20), line("C", yearly: 30), line("D", yearly: 40), line("E", yearly: 50)]
        let cancelled = [line("Gone cheap", yearly: 1, status: .cancelled), line("Gone dear", yearly: 1_000, status: .cancelled)]
        XCTAssertEqual(held(five + cancelled), [])
        let many = (0..<20).map { line("Long gone \($0)", yearly: Decimal($0), status: .cancelled) }
        XCTAssertEqual(held(many + five), [], "however many are cancelled")

        // Six charging (a trial among them): exactly one held, the cheapest charging one.
        let six = cancelled + five + [line("F", yearly: 60, status: .trial)]
        XCTAssertEqual(held(six), ["A"])
        XCTAssertEqual(tracked(six), ["Gone cheap", "Gone dear", "B", "C", "D", "E", "F"])
    }

    func testPauselysOwnLineIsHeldBeforeAnotherThatCostsTheSameOrLess() {
        let own = PaymentManager.ownName
        // It costs more than "Cheap" and is still the one held.
        let dearer = [line(own, yearly: 60), line("Cheap", yearly: 10), line("B", yearly: 100),
                      line("C", yearly: 200), line("D", yearly: 300), line("E", yearly: 400)]
        XCTAssertEqual(held(dearer), [own])

        // The same cost, and older with the lower id, so a plain tie would keep it.
        let same = [line(own, yearly: 50, day: 0, id: uid("0")), line("Same", yearly: 50, day: 9, id: uid("F")),
                    line("B", yearly: 100), line("C", yearly: 200), line("D", yearly: 300), line("E", yearly: 400)]
        XCTAssertEqual(held(same), [own])

        // After every other one, even when it is the dearest of all.
        let dearest = dearer.map { $0.name == own ? line(own, yearly: 1_000) : $0 } + [line("F", yearly: 500)]
        XCTAssertEqual(held(dearest), [own, "Cheap"])

        // Picked, it is tracked like any pick.
        XCTAssertEqual(held(dearer, picked: ids([own], in: dearer)), ["Cheap"])
    }

    func testTrackedKeepsTheListsOrder() {
        let list = [line("Mid", yearly: 100), line("Gone", yearly: 5, status: .cancelled), line("Cheapest", yearly: 1),
                    line("Dear", yearly: 900), line("Low", yearly: 2), line("High", yearly: 500),
                    line("Trial", yearly: 300, status: .trial), line("Lower", yearly: 3)]
        XCTAssertEqual(held(list), ["Cheapest", "Low"])
        XCTAssertEqual(tracked(list), ["Mid", "Gone", "Dear", "High", "Trial", "Lower"])

        // Picks change which are held, not where the tracked ones stand.
        let picked = ids(["Lower", "Cheapest"], in: list)
        XCTAssertEqual(held(list, picked: picked), ["Mid", "Low"])
        XCTAssertEqual(tracked(list, picked: picked), ["Gone", "Cheapest", "Dear", "High", "Trial", "Lower"])
    }
}

// MARK: - The person's choice of which five (FreePlanPicks)

@MainActor
final class FreePlanPicksTests: XCTestCase {

    private var suiteName = ""
    private var defaults: UserDefaults!
    private let key = FreePlanPicks.storageKey

    override func setUp() async throws {
        suiteName = "FreePlanLapseTests.picks.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
    }

    func testTheKeyAndAnEmptyStart() {
        XCTAssertEqual(FreePlanPicks.storageKey, "free_plan_picked_ids")
        XCTAssertEqual(FreePlanPicks(defaults: defaults).ids, [])
    }

    func testPicksAreSavedInTheirOrder() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        let picks = FreePlanPicks(defaults: defaults)
        picks.set([c, a, b])
        XCTAssertEqual(picks.ids, [c, a, b])
        XCTAssertEqual(defaults.stringArray(forKey: key), [c, a, b].map(\.uuidString))
        XCTAssertEqual(FreePlanPicks(defaults: defaults).ids, [c, a, b], "read back by another instance")

        picks.set([b, c])
        XCTAssertEqual(picks.ids, [b, c], "a new choice replaces the old one")
    }

    func testARepeatedIdKeepsItsFirstPlace() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        let picks = FreePlanPicks(defaults: defaults)
        picks.set([a, b, a, c, b])
        XCTAssertEqual(picks.ids, [a, b, c])
        XCTAssertEqual(defaults.stringArray(forKey: key), [a, b, c].map(\.uuidString))
    }

    func testChoosingNoneRemovesTheKey() {
        let picks = FreePlanPicks(defaults: defaults)
        picks.set([UUID()])
        XCTAssertNotNil(defaults.object(forKey: key))
        picks.set([])
        XCTAssertNil(defaults.object(forKey: key))
        XCTAssertEqual(picks.ids, [])
    }

    func testClearRemovesTheKey() {
        let picks = FreePlanPicks(defaults: defaults)
        picks.set([UUID(), UUID()])
        picks.clear()
        XCTAssertNil(defaults.object(forKey: key))
        XCTAssertEqual(picks.ids, [])
    }

    func testTheIdsAreReadFromTheDefaultsEachTime() {
        let (a, b) = (UUID(), UUID())
        let picks = FreePlanPicks(defaults: defaults)
        XCTAssertEqual(picks.ids, [])
        defaults.set([a.uuidString, b.uuidString], forKey: key)
        XCTAssertEqual(picks.ids, [a, b])
        defaults.removeObject(forKey: key)
        XCTAssertEqual(picks.ids, [])
    }

    func testOnlyTheDefaultsItWasGivenAreWritten() {
        let before = UserDefaults.standard.object(forKey: key) as? [String]
        FreePlanPicks(defaults: defaults).set([UUID()])
        XCTAssertEqual(UserDefaults.standard.object(forKey: key) as? [String], before)
    }
}

// MARK: - Pro ends and comes back, on the shared store

@MainActor
final class FreePlanLapseStoreTests: XCTestCase {

    private let store = SubscriptionStore.shared
    private let storeKit = StoreKitManager.shared
    private let payments = PaymentManager.shared
    private var realEntitlements: (() async -> [StoreKitManager.Entitlement])!
    private var savedGrant: String?

    override func setUp() async throws {
        realEntitlements = storeKit.currentEntitlements
        savedGrant = KeychainManager.shared.get("pausely_pro_grant")
        KeychainManager.shared.delete(key: "pausely_pro_grant")
    }

    /// Ends on the free tier with the real source back in place, as ProTierTests leaves it.
    override func tearDown() async throws {
        storeKit.currentEntitlements = { [] }
        if let savedGrant {
            KeychainManager.shared.save(savedGrant, forKey: "pausely_pro_grant")
        } else {
            KeychainManager.shared.delete(key: "pausely_pro_grant")
        }
        await payments.updateCurrentEntitlements()
        storeKit.currentEntitlements = realEntitlements
    }

    private func appStoreSays(_ entitlements: [StoreKitManager.Entitlement]) async {
        storeKit.currentEntitlements = { entitlements }
        await payments.updateCurrentEntitlements()
    }

    private func proStarts() async {
        await appStoreSays([.init(productID: StoreKitManager.ProductID.monthly.rawValue)])
    }

    private func proEnds() async {
        await appStoreSays([])
    }

    private func enterSandbox() -> StoreSandbox {
        let sandbox = StoreSandbox()
        UserDefaults.standard.set(false, forKey: "debug_premium_override")
        UserDefaults.standard.set(false, forKey: "debug_free_pro")
        CurrencyManager.shared.selectedCurrency = "USD"
        FreePlanPicks.shared.clear()
        return sandbox
    }

    private func ids(_ names: [String], in list: [Subscription]) -> [UUID] {
        names.compactMap { name in list.first { $0.name == name }?.id }
    }

    /// The trial: Pro starts and eight charging subscriptions in dollars are added, the stand-in account
    /// online. A year: Gym 360, Music 300, Tools 240, News 192, Games 144, Stream 108, Domain 60, Cloud 48.
    /// Domain is billed once a year, so by its price (60) it would be the dearest of all. A month all
    /// eight come to 121. Nil, after saying why, when that could not be set up.
    private func eightAddedDuringTheTrial(_ sandbox: StoreSandbox) async -> [Subscription]? {
        guard TallyImporter.waitingLines().isEmpty else {
            XCTFail("This simulator has lines kept for later; Pro starting would add them to the list")
            return nil
        }
        sandbox.transport.canSend = true
        await proStarts()
        guard payments.isPremium, !FreePlanWatch.applies else {
            XCTFail("Pro did not start")
            return nil
        }
        let prices: [(String, Decimal, BillingFrequency)] = [
            ("Stream", 9, .monthly), ("Music", 25, .monthly), ("Cloud", 4, .monthly), ("News", 16, .monthly),
            ("Gym", 30, .monthly), ("Domain", 60, .yearly), ("Games", 12, .monthly), ("Tools", 20, .monthly)
        ]
        let list = prices.map { TestFactories.makeSubscription(name: $0.0, amount: $0.1, currency: "USD", billingFrequency: $0.2) }
        for subscription in list {
            do {
                _ = try await store.addSubscription(subscription)
            } catch {
                XCTFail("Pro refused \(subscription.name): \(error)")
                return nil
            }
        }
        XCTAssertEqual(Set(sandbox.transport.rows.keys), Set(list.map(\.id)), "the account has all eight")
        XCTAssertEqual(store.onHold.map(\.name), [])
        XCTAssertEqual(store.totalMonthlySpend, 121)
        XCTAssertEqual(store.totalAnnualSpend, 1_452)
        return list
    }

    func testWhenProEndsEveryRowStaysAndTheCheapestBeyondFiveAreHeld() async {
        let sandbox = enterSandbox()
        if let list = await eightAddedDuringTheTrial(sandbox) {
            await proEnds()
            XCTAssertEqual(payments.currentTier, .free)
            XCTAssertTrue(FreePlanWatch.applies)

            // Nothing left the list or the account, and nothing was cancelled.
            XCTAssertEqual(store.subscriptions.count, 8)
            XCTAssertEqual(Set(store.subscriptions.map(\.id)), Set(list.map(\.id)))
            XCTAssertEqual(store.subscriptions.filter(\.renewsAutomatically).count, 8, "held is not cancelled")
            XCTAssertFalse(sandbox.transport.calls.contains("delete"), "\(sandbox.transport.calls)")
            XCTAssertEqual(Set(sandbox.transport.rows.keys), Set(list.map(\.id)))

            // The three cheapest by what they cost a year, the dearest of them first.
            XCTAssertEqual(store.onHold.map(\.name), ["Stream", "Domain", "Cloud"])
            XCTAssertEqual(FreePlanWatch.onHold(in: store.subscriptions), Set(ids(["Stream", "Domain", "Cloud"], in: list)))
            let held: Set<String> = ["Stream", "Domain", "Cloud"]
            let rest = store.subscriptions.map(\.name).filter { !held.contains($0) }
            XCTAssertEqual(store.tracked.map(\.name), rest)
            XCTAssertEqual(FreePlanWatch.tracked(store.subscriptions).map(\.name), rest)

            // The totals are the five tracked: 12 + 16 + 20 + 25 + 30 a month.
            XCTAssertEqual(store.totalMonthlySpend, 103)
            XCTAssertEqual(store.totalAnnualSpend, 1_236)
        }
        await proEnds()
        await sandbox.restore()
    }

    func testWhenProComesBackNothingIsHeldAndTheTotalsCountAllEight() async {
        let sandbox = enterSandbox()
        if let list = await eightAddedDuringTheTrial(sandbox) {
            await proEnds()
            XCTAssertEqual(store.onHold.count, 3, "the lapse held three")
            // A choice made while on the free plan holds nothing once Pro is back.
            await FreePlanWatch.choose(ids(["Cloud", "Domain"], in: list))

            await proStarts()
            XCTAssertFalse(FreePlanWatch.applies)
            XCTAssertEqual(store.onHold.map(\.name), [])
            XCTAssertEqual(FreePlanWatch.onHold(in: store.subscriptions), [])
            XCTAssertEqual(store.tracked.map(\.id), store.subscriptions.map(\.id))
            XCTAssertEqual(Set(store.subscriptions.map(\.id)), Set(list.map(\.id)))
            XCTAssertEqual(store.totalMonthlySpend, 121)
            XCTAssertEqual(store.totalAnnualSpend, 1_452)
            XCTAssertFalse(sandbox.transport.calls.contains("delete"), "\(sandbox.transport.calls)")
        }
        await proEnds()
        await sandbox.restore()
    }

    func testChoosingWhichFiveMovesWhatIsHeldAndTheTotalsFollow() async {
        let sandbox = enterSandbox()
        if let list = await eightAddedDuringTheTrial(sandbox) {
            await proEnds()
            XCTAssertEqual(store.onHold.map(\.name), ["Stream", "Domain", "Cloud"])

            // The two cheapest picked: they are tracked, with the three dearest of the rest (Gym, Music, Tools).
            let two = ids(["Cloud", "Domain"], in: list)
            await FreePlanWatch.choose(two)
            XCTAssertEqual(FreePlanPicks.shared.ids, two)
            XCTAssertEqual(UserDefaults.standard.stringArray(forKey: FreePlanPicks.storageKey), two.map(\.uuidString))
            XCTAssertEqual(store.onHold.map(\.name), ["News", "Games", "Stream"])
            XCTAssertEqual(store.totalMonthlySpend, 84)   // 4 + 5 + 30 + 25 + 20
            XCTAssertEqual(store.totalAnnualSpend, 1_008)

            // Five picked outright: the other three are held.
            await FreePlanWatch.choose(ids(["Stream", "Cloud", "Domain", "Games", "News"], in: list))
            XCTAssertEqual(store.onHold.map(\.name), ["Gym", "Music", "Tools"])
            XCTAssertEqual(store.totalMonthlySpend, 46)   // 9 + 4 + 5 + 12 + 16
            XCTAssertEqual(store.totalAnnualSpend, 552)

            // No choice: the dearest five again.
            await FreePlanWatch.choose([])
            XCTAssertEqual(FreePlanPicks.shared.ids, [])
            XCTAssertNil(UserDefaults.standard.object(forKey: FreePlanPicks.storageKey))
            XCTAssertEqual(store.onHold.map(\.name), ["Stream", "Domain", "Cloud"])
            XCTAssertEqual(store.totalMonthlySpend, 103)
            XCTAssertEqual(store.totalAnnualSpend, 1_236)

            XCTAssertEqual(Set(store.subscriptions.map(\.id)), Set(list.map(\.id)), "choosing removes nothing")
            XCTAssertFalse(sandbox.transport.calls.contains("delete"), "\(sandbox.transport.calls)")
        }
        await proEnds()
        await sandbox.restore()
    }

    /// The picker opened on what is held: a row for each subscription, chosen as itself, saved only with all
    /// five places filled, and its choice becomes the plan's. Opened before the plan held anything (the
    /// swap), a Save that comes once some are held deletes nothing.
    func testThePickerChoosesWhichFiveAndNeverSwapsOutWhatIsHeld() async {
        let sandbox = enterSandbox()
        if let list = await eightAddedDuringTheTrial(sandbox) {
            await proEnds()
            let picker = FreeLimitPickerSheet(store: store, currencyManager: .shared, holding: true, onSeePro: {})
            XCTAssertEqual(Set(picker.candidates.compactMap(\.subscriptionId)), Set(list.map(\.id)), "one row each")
            XCTAssertEqual(picker.maxSelection, 5)
            XCTAssertTrue(picker.requiresAll)
            XCTAssertEqual(picker.proCount, 8)

            let five = ids(["Stream", "Cloud", "Domain", "Games", "News"], in: list)
            picker.onSave(Set(five.map(\.uuidString)))
            for _ in 0..<200 where FreePlanPicks.shared.ids.isEmpty { await Task.yield() }
            // Kept in the order of what they cost a year: Games 144, News 192 → News, Games, Stream, Domain, Cloud.
            XCTAssertEqual(FreePlanPicks.shared.ids, ids(["News", "Games", "Stream", "Domain", "Cloud"], in: list))
            for _ in 0..<200 where store.totalMonthlySpend != 46 { await Task.yield() }
            XCTAssertEqual(store.onHold.map(\.name), ["Gym", "Music", "Tools"])
            XCTAssertEqual(store.totalMonthlySpend, 46)

            let stale = FreeLimitPickerSheet(store: store, currencyManager: .shared, holding: false, onSeePro: {})
            stale.onSave(["Gym"])
            for _ in 0..<50 { await Task.yield() }
            XCTAssertEqual(Set(store.subscriptions.map(\.id)), Set(list.map(\.id)), "the swap deleted nothing")
            XCTAssertFalse(sandbox.transport.calls.contains("delete"), "\(sandbox.transport.calls)")
        }
        await proEnds()
        await sandbox.restore()
    }
}
