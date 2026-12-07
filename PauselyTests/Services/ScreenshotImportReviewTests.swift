import XCTest
@testable import Pausely

/// The screenshot importer's review (`ScreenshotImportSupport`): the title counts only what looks like a
/// subscription, a row shows the charges it was seen on and says when its period is a guess, and a row matched to a
/// subscription already on the list never changes that subscription's period or takes a price in a currency it
/// only assumed.
@MainActor
final class ScreenshotImportReviewTests: XCTestCase {

    private var sandbox: StoreSandbox!

    override func setUp() async throws {
        sandbox = StoreSandbox()
    }

    override func tearDown() async throws {
        await sandbox.restore()
        sandbox = nil
    }

    private typealias Item = ScreenshotParser.DetectedItem

    /// A row as the parser hands it over; `known` is a service the catalog knows (all the names here are, but the gym's).
    private func row(_ name: String, _ amount: String, currency: String = "USD", frequency: BillingFrequency = .monthly,
                     doubt: ScreenshotParser.Doubt? = nil, periodAssumed: Bool = false, currencyAssumed: Bool = false,
                     seenOn: [Date] = [], renewal: Date? = nil, known: Bool = true) -> Item {
        var item = Item(id: name.lowercased(), name: name, category: "Other", amount: Decimal(string: amount), currency: currency,
                        frequency: frequency, renewalDate: renewal ?? seenOn.max(), trialEndsAt: nil, isCancelled: false, doubt: doubt,
                        periodAssumed: periodAssumed, currencyAssumed: currencyAssumed, seenOn: seenOn)
        item.knownService = known
        return item
    }

    /// A day this many days from today, at noon.
    private func days(_ count: Int) -> Date {
        Calendar.billing.noon(of: Calendar.billing.date(byAdding: .day, value: count, to: Date())!)
    }

    private func day(_ date: Date) -> String { plain(L10n.day(date)) }
    private func money(_ amount: Decimal, _ currency: String) -> String { plain(MoneyFormat.string(amount, currency, locale: L10n.locale)) }

    private func detail(_ item: Item, existing: Subscription? = nil, otherCharge: Bool = false, ticked: Bool = true) -> String? {
        ScreenshotImportSupport.detailLine(
            for: item, existing: existing,
            fillsDate: existing.map { ScreenshotImportSupport.canFillDate(existing: $0, item: item) } ?? false,
            updatesPrice: existing.map { ScreenshotImportSupport.canUpdatePrice(existing: $0, item: item) } ?? false,
            keptForLater: false, otherCharge: otherCharge, ticked: ticked).map(plain)
    }

    /// Without the no-break spaces that keep a date or a fact on one line.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    // MARK: - S1 Likely subscriptions and other charges

    func testTheTitleCountsOnlyWhatLooksLikeASubscription() {
        let rows = [row("Netflix", "15.49"), row("The Times", "4.00", doubt: .everyFourWeeks), row("Water", "30.00", doubt: .everyTwoMonths),
                    row("Starbucks", "5.25", doubt: .mayNotRepeat), row("Shell", "48.20", doubt: .mayNotRepeat), row("Hydro One", "96.20", doubt: .aBill)]
        XCTAssertEqual(rows.filter(ScreenshotImportSupport.isLikely).map(\.name), ["Netflix", "The Times", "Water"])
        XCTAssertEqual(ScreenshotImportSupport.reviewTitle(likelyCount: 3), "Found 3 subscriptions")
        XCTAssertEqual(ScreenshotImportSupport.reviewTitle(likelyCount: 1), "Found 1 subscription")
        XCTAssertEqual(ScreenshotImportSupport.reviewTitle(likelyCount: 0), "No active subscriptions found")
        // R20: some of them left for the person to choose: the title says how many were read and asks.
        XCTAssertEqual(ScreenshotImportSupport.reviewTitle(likelyCount: 3, tickedCount: 3), "Found 3 subscriptions")
        XCTAssertEqual(ScreenshotImportSupport.reviewTitle(likelyCount: 4, tickedCount: 2), "Found 4. Select the ones that are yours.")
        XCTAssertEqual(ScreenshotImportSupport.reviewTitle(likelyCount: 1, tickedCount: 0), "Found 1. Select it if it is yours.")
    }

    /// R20: a row starts ticked only when the catalog knows its name and it has a price. A name it does not know stays on
    /// the first slip, unticked, even on a list of recurring payments.
    func testOnlyAServiceTheCatalogKnowsStartsTicked() {
        let gym = row("Lumen Fitness", "39.00", known: false)
        XCTAssertTrue(ScreenshotImportSupport.isLikely(gym), "on the first slip")
        XCTAssertFalse(ScreenshotImportSupport.readyToTick(gym))
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(gym, existing: nil, keptForLater: false))
        XCTAssertTrue(ScreenshotImportSupport.startsTicked(row("Netflix", "15.49"), existing: nil, keptForLater: false))
        let items = ScreenshotImportDemo.recurring(currency: "USD", rates: .fallback)
        XCTAssertEqual(Set(items.filter(ScreenshotImportSupport.readyToTick).map(\.name)), ["Netflix", "Spotify"], "\(items.map(\.name))")
        XCTAssertEqual(Set(items.filter { ScreenshotImportSupport.isLikely($0) && !ScreenshotImportSupport.readyToTick($0) }.map(\.name)),
                       ["Lumen Fitness", "Brightline Cloud"], "\(items.map(\.name))")
        XCTAssertEqual(items.first { $0.name == "Northside Water" }?.doubt, .aBill)
    }

    // MARK: - S2 The evidence

    func testARowShowsTheChargesItWasSeenOnAndThatItsPeriodIsAGuess() {
        let twice = row("Corner Gym", "40.00", periodAssumed: true, seenOn: [days(-11), days(-41)])
        XCTAssertEqual(detail(twice), "Charged \(day(days(-41))) and \(day(days(-11))) · Counted as monthly", "oldest first")
        let thrice = row("Corner Gym", "40.00", frequency: .weekly, seenOn: [days(-25), days(-11), days(-18)])
        XCTAssertEqual(detail(thrice), "Charged 3 times, last \(day(days(-11)))", "a period read from the days is not a guess")
        let today = row("Netflix", "15.49", periodAssumed: true, seenOn: [days(0)])
        XCTAssertEqual(detail(today), "Last charged \(day(days(0))) · Counted as monthly", "charged today is not renewing today")
    }

    // MARK: - A2, A3 An other charge claims no period until it is ticked

    func testAnUntickedOtherChargeShowsNoPeriodAndTickingItDoes() {
        let gas = row("Shell Oil", "48.20", doubt: .mayNotRepeat, periodAssumed: true, seenOn: [days(-3)])
        XCTAssertFalse(ScreenshotImportSupport.showsPeriod(gas, otherCharge: true, ticked: false), "one tank of petrol is not $48.20/mo")
        XCTAssertTrue(ScreenshotImportSupport.showsPeriod(gas, otherCharge: true, ticked: true), "ticking it counts it monthly")
        XCTAssertTrue(ScreenshotImportSupport.showsPeriod(gas, otherCharge: false, ticked: false))
        XCTAssertEqual(detail(gas, otherCharge: true, ticked: false), "Charged \(day(days(-3)))")
        XCTAssertEqual(detail(gas, otherCharge: true, ticked: true), "Charged \(day(days(-3))) · Counted as monthly")
        // VoiceOver reads the same price, and still hears what the section's heading says.
        let price = money(Decimal(string: "48.20")!, "USD")
        func spoken(ticked: Bool) -> String {
            plain(ScreenshotImportSupport.rowSummary(gas, existing: nil, fillsDate: false, updatesPrice: false, keptForLater: false,
                                                     otherCharge: true, ticked: ticked))
        }
        XCTAssertEqual(spoken(ticked: false), "Shell Oil, \(price), Charged \(day(days(-3))) · Nothing here says it repeats")
        XCTAssertEqual(spoken(ticked: true), "Shell Oil, \(plain(BillingFrequency.monthly.priced(price))), "
                       + "Charged \(day(days(-3))) · Nothing here says it repeats · Counted as monthly")
        // A period that was read is shown ticked or not.
        let read = row("The Times", "4.00", doubt: .everyFourWeeks)
        XCTAssertTrue(ScreenshotImportSupport.showsPeriod(read, otherCharge: true, ticked: false))
    }

    func testABillUnderOtherChargesSaysSoInFewWords() {
        let bill = row("Hydro One", "96.20", doubt: .aBill, periodAssumed: true, seenOn: [days(-6)])
        XCTAssertEqual(detail(bill, otherCharge: true, ticked: false), "Charged \(day(days(-6))) · A bill rather than a subscription")
    }

    // MARK: - S3 Never damage what is already on the list

    func testAnAssumedPeriodIsTheListedSubscriptionsOwn() async {
        let listed = TestFactories.makeSubscription(name: "Amazon Prime", amount: 139, currency: "USD", billingFrequency: .yearly,
                                                    nextBillingDate: days(22))
        let same = row("Amazon Prime", "139.00", periodAssumed: true, currencyAssumed: true, seenOn: [days(-8)])
        XCTAssertFalse(ScreenshotImportSupport.canUpdatePrice(existing: listed, item: same))
        XCTAssertFalse(ScreenshotImportSupport.canFillDate(existing: listed, item: same))
        XCTAssertEqual(detail(same, existing: listed), "Last charged \(day(days(-8))) · Already on your list", "nothing to update, no guess said")
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(same, existing: listed, keptForLater: false))

        let higher = row("Amazon Prime", "149.00", periodAssumed: true, currencyAssumed: true, seenOn: [days(-8)])
        XCTAssertTrue(ScreenshotImportSupport.canUpdatePrice(existing: listed, item: higher))
        print("REVIEW price change: \(detail(higher, existing: listed) ?? "")")
        XCTAssertEqual(detail(higher, existing: listed),
                       "Last charged \(day(days(-8))) · Price changed: \(money(139, "USD")) → \(money(149, "USD"))", "the same period, so none said")
        XCTAssertTrue(ScreenshotImportSupport.isPriceIncrease(existing: listed, item: higher, rates: .fallback))
        XCTAssertTrue(ScreenshotImportSupport.startsTicked(higher, existing: listed, keptForLater: false), "a bare $ is the listed dollar")
        let line = ScreenshotImportSupport.tallyLine(for: higher, existing: listed)
        XCTAssertNil(line?.frequency, "an assumed period is not sent")
        XCTAssertEqual(ScreenshotImportSupport.tallyLine(for: higher, existing: nil)?.frequency, .monthly, "a new one is monthly")

        let store = SubscriptionStore.shared
        _ = try? await store.addSubscription(listed)
        let renewal = store.subscriptions.first { $0.name == "Amazon Prime" }?.nextBillingDate
        XCTAssertNotNil(renewal)
        let outcome = await TallyImporter.add([line].compactMap { $0 }, into: store, updatePriceChanges: true)
        XCTAssertEqual(outcome.pricesUpdated, ["Amazon Prime"])
        let after = store.subscriptions.first { $0.name == "Amazon Prime" }
        XCTAssertEqual(after?.billingFrequency, .yearly, "still yearly")
        XCTAssertEqual(after?.amount, Decimal(string: "149.00"))
        XCTAssertEqual(after?.nextBillingDate, renewal, "its renewal date is kept")
    }

    func testAPriceInACurrencyOnlyAssumedIsShownButNotTicked() {
        let listed = TestFactories.makeSubscription(name: "ChatGPT Plus", amount: 20, currency: "USD", nextBillingDate: days(3))
        let assumedCAD = row("ChatGPT Plus", "28.14", currency: "CAD", periodAssumed: true, currencyAssumed: true, seenOn: [days(-27)])
        XCTAssertTrue(ScreenshotImportSupport.canUpdatePrice(existing: listed, item: assumedCAD), "shown as a price change")
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(assumedCAD, existing: listed, keptForLater: false))
        let readCAD = row("ChatGPT Plus", "28.14", currency: "CAD", periodAssumed: true, currencyAssumed: false, seenOn: [days(-27)])
        XCTAssertTrue(ScreenshotImportSupport.startsTicked(readCAD, existing: listed, keptForLater: false), "CA$ read on the screenshot")
    }

    func testDoubtsAndRowsKeptForLaterNeverStartTicked() {
        XCTAssertTrue(ScreenshotImportSupport.startsTicked(row("Netflix", "15.49"), existing: nil, keptForLater: false))
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(row("Starbucks", "5.25", doubt: .mayNotRepeat), existing: nil, keptForLater: false))
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(row("Hydro One", "96.20", doubt: .aBill), existing: nil, keptForLater: false))
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(row("Netflix", "15.49"), existing: nil, keptForLater: true))
        var cancelled = row("Hulu", "18.99")
        cancelled.isCancelled = true
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(cancelled, existing: nil, keptForLater: false))
        var priceless = row("Paramount+", "1")
        priceless.amount = nil
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(priceless, existing: nil, keptForLater: false))
    }

    // MARK: - S5 The bank demo is the parser's own reading

    func testTheBankDemoIsWhatTheParserReads() {
        let items = ScreenshotImportDemo.bank(currency: "USD", rates: .fallback)
        let likely = items.filter(ScreenshotImportSupport.isLikely)
        XCTAssertEqual(Set(likely.map(\.name)), ["Netflix", "Spotify", "Corner Gym"], "\(items.map(\.name))")
        XCTAssertEqual(Set(items.filter { !ScreenshotImportSupport.isLikely($0) }.map(\.name)),
                       ["Starbucks Store", "Shell Oil", "Target", "Hydro One"], "\(items.map(\.name))")
        XCTAssertEqual(items.first { $0.name == "Corner Gym" }?.seenOn.count, 2)
        XCTAssertEqual(items.first { $0.name == "Corner Gym" }?.periodAssumed, false, "a month between its charges")
        XCTAssertEqual(items.first { $0.name == "Hydro One" }?.doubt, .aBill)
        let charges: Set<Decimal> = Set(["15.49", "5.25", "11.99", "48.20", "40.00", "96.20", "32.17"].compactMap { Decimal(string: $0) })
        XCTAssertTrue(items.allSatisfy { $0.amount.map(charges.contains) == true }, "no balance, no salary: \(items.map(\.amount))")
        // R20: the gym's name is not in the catalog: it is on the first slip, left for the person to tick.
        XCTAssertEqual(items.filter { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) }.map(\.name).sorted(),
                       ["Netflix", "Spotify"])
    }

    // MARK: - U3 A screenshot that adds nothing says so

    /// Through the merge a second scan goes through: the same screenshot again changes nothing and gets the note; a new
    /// row, a new price, or the same row seen on another day (which moves it) is something, and gets none.
    func testAScanThatAddsNothingSaysSoAndOneThatAddsAnythingDoesNot() {
        let listed = [row("Netflix", "15.49", doubt: .mayNotRepeat, periodAssumed: true, seenOn: [days(-3)]),
                      row("Spotify", "11.99", periodAssumed: true, seenOn: [days(-5)])]
        func afterScanning(_ parsed: [Item]) -> [Item] {
            var list = listed
            ScreenshotParser.mergeBatch(parsed, into: &list, defaultCurrency: "USD")
            return list
        }
        XCTAssertTrue(ScreenshotImportSupport.addsNothing(before: listed, after: afterScanning(listed.reversed())), "the same rows again")
        XCTAssertFalse(ScreenshotImportSupport.addsNothing(before: listed, after: afterScanning([row("Hulu", "17.99", seenOn: [days(-2)])])),
                       "a new row")
        var dearer = listed
        dearer[1].amount = Decimal(string: "12.99")
        XCTAssertFalse(ScreenshotImportSupport.addsNothing(before: listed, after: dearer), "a changed price")
        XCTAssertFalse(ScreenshotImportSupport.addsNothing(before: listed, after: afterScanning([row("Spotify", "12.99", periodAssumed: true,
                                                                                                    seenOn: [days(-2)])])),
                       "a later charge at a new price, through the merge")
        let seenAgain = afterScanning([row("Netflix", "15.49", doubt: .mayNotRepeat, periodAssumed: true, seenOn: [days(-34)])])
        XCTAssertNotEqual(seenAgain.first { $0.name == "Netflix" }?.seenOn.count, 1, "the second sighting is on the row")
        XCTAssertFalse(ScreenshotImportSupport.addsNothing(before: listed, after: seenAgain), "a second sighting that moves the row")
        XCTAssertEqual(ScreenshotImportSupport.nothingNewNote(images: 1), "Nothing new in that screenshot.")
        XCTAssertEqual(ScreenshotImportSupport.nothingNewNote(images: 2), "Nothing new in those screenshots.")
    }

    // MARK: - U1 Images that could not be read

    func testAnImageThatCouldNotBeReadIsTitledSoAndAPartlyReadBatchIsNoted() {
        XCTAssertEqual(ScreenshotImportSupport.unreadablePage(failed: 1, total: 1)?.title, "Couldn't read that image")
        XCTAssertEqual(ScreenshotImportSupport.unreadablePage(failed: 1, total: 1)?.body,
                       "Check that the photo is downloaded to this iPhone, then try again.")
        XCTAssertEqual(ScreenshotImportSupport.unreadablePage(failed: 3, total: 3)?.title, "Couldn't read those images")
        XCTAssertEqual(ScreenshotImportSupport.unreadablePage(failed: 3, total: 3)?.body,
                       "Check that the photos are downloaded to this iPhone, then try again.")
        XCTAssertNil(ScreenshotImportSupport.unreadablePage(failed: 1, total: 2), "one of two read: the review, with a note")
        XCTAssertNil(ScreenshotImportSupport.unreadablePage(failed: 0, total: 1))
        XCTAssertEqual(ScreenshotImportSupport.unreadableNote(failed: 1), "1 image couldn't be read and was skipped.")
        XCTAssertEqual(ScreenshotImportSupport.unreadableNote(failed: 2), "2 images couldn't be read and were skipped.")
        XCTAssertNil(ScreenshotImportSupport.unreadableNote(failed: 0))
    }

    // MARK: - Free screenshot import allowance

    /// Reading is free; the free import is used only by an import that put something on the list (2026-12-06). Closing
    /// the review, or leaving the free-limit picker without choosing, adds nothing and uses nothing.
    func testOnlyAnImportThatAddedSomethingUsesTheFreeImport() {
        XCTAssertFalse(ScreenshotImportSupport.usesFreeImport(TallyImporter.Outcome()), "an import that added nothing")
        XCTAssertFalse(ScreenshotImportSupport.usesFreeImport(TallyImporter.Outcome(alreadyListed: ["Netflix"])),
                       "every row already on the list, nothing changed")
        XCTAssertTrue(ScreenshotImportSupport.usesFreeImport(TallyImporter.Outcome(added: ["Netflix"])))
        XCTAssertTrue(ScreenshotImportSupport.usesFreeImport(TallyImporter.Outcome(waiting: ["Hulu"])), "kept, waiting for room")
        XCTAssertTrue(ScreenshotImportSupport.usesFreeImport(TallyImporter.Outcome(alreadyListed: ["Netflix"], datesFilled: ["Netflix"])))
        XCTAssertTrue(ScreenshotImportSupport.usesFreeImport(TallyImporter.Outcome(alreadyListed: ["Netflix"], pricesUpdated: ["Netflix"])))
    }

    func testScreenshotLimitPaywallContextPrioritizesUnlimitedScreenshots() {
        let context = ScreenshotImportSupport.paywallContext(
            trigger: .batchScreenshotImport,
            chosenItems: [],
            existingCharging: [],
            outcome: nil,
            displayCurrency: "USD",
            rates: .fallback,
            screenshotLimitReached: true
        )
        XCTAssertEqual(context.trigger, .batchScreenshotImport)
        XCTAssertTrue(context.screenshotLimitReached)
        XCTAssertEqual(PaywallCase.orderedFeatures(prioritizing: context.trigger).first, .batchScreenshotImport)
        XCTAssertEqual(ProFeature.batchScreenshotImport.title, "Unlimited screenshot imports (up to 10 at once)")
    }
}
