import XCTest
@testable import Pausely

/// A subscription found through Google's own sign-in (the Gmail API) is Google user data: Google's Limited
/// Use rules keep it out of anything pooled across people, so it carries a mark from the finding to the
/// server, where `spend_benchmark` leaves it out (the database rig holds that half). The mark must reach the
/// row, survive every round trip, and never be lost by a server that has not had its column added yet.
@MainActor
final class GoogleUserDataTests: XCTestCase {

    private let catalog = MerchantCatalog.builtin
    private let gmail = "gmail-account"
    private let imap = "imap-account"

    private func receipt(_ id: String, sources: [String]?, domain: String = "netflix.com", name: String = "Netflix") -> ReceiptSignal {
        ReceiptSignal(id: id, date: Date(timeIntervalSince1970: 1_790_000_000), senderDomain: domain, senderName: name,
                      merchantHint: nil, platform: "direct", kind: .charge, amount: 15.49, currency: "USD", cadenceHint: .monthly,
                      trialDays: nil, renewalLanguage: true, oneTimeLanguage: false, promotional: false, sources: sources)
    }

    private func found(domain: String = "netflix.com", name: String = "Netflix") throws -> FoundSubscription {
        let key = try XCTUnwrap(catalog.resolve(hint: nil, senderName: name, senderDomain: domain)?.key)
        return FoundSubscription(proven: ProvenSubscription(
            id: "\(key)|monthly|USD", name: name, merchantKey: key, category: nil, cancelURL: nil, amount: 15.49, currency: "USD",
            frequency: .monthly, lastChargeDate: nil, nextBillingDate: nil, status: .active, score: 90, tier: .confirmed,
            evidence: [], reasons: [], previousAmount: nil, trialEndsOn: nil))
    }

    // MARK: Which findings are Google's

    func testWithNoGmailInboxNothingIsMarked() throws {
        let ledger = [receipt("a", sources: [imap]), receipt("b", sources: nil)]
        XCTAssertFalse(GoogleUserData.marks(try found(), ledger: ledger, googleAccountIDs: [], catalog: catalog))
    }

    func testAFindingWithAReceiptFromTheGmailInboxIsMarked() throws {
        let ledger = [receipt("a", sources: [imap]), receipt("b", sources: [imap, gmail])]
        XCTAssertTrue(GoogleUserData.marks(try found(), ledger: ledger, googleAccountIDs: [gmail], catalog: catalog))
    }

    func testAFindingReadOnlyFromAnotherInboxIsNotMarked() throws {
        // Another merchant's receipt from Gmail does not mark this one.
        let ledger = [receipt("a", sources: [imap]), receipt("s", sources: [gmail], domain: "spotify.com", name: "Spotify")]
        XCTAssertFalse(GoogleUserData.marks(try found(), ledger: ledger, googleAccountIDs: [gmail], catalog: catalog))
    }

    func testAReceiptSavedBeforeInboxesWereTrackedCountsAsGooglesWhileGmailIsConnected() throws {
        let ledger = [receipt("a", sources: [imap]), receipt("old", sources: nil)]
        XCTAssertTrue(GoogleUserData.marks(try found(), ledger: ledger, googleAccountIDs: [gmail], catalog: catalog))
        XCTAssertTrue(GoogleUserData.marks(try found(), ledger: [receipt("empty", sources: [])], googleAccountIDs: [gmail], catalog: catalog))
    }

    func testAFindingWithNoReceiptLeftToTraceIsMarkedWhileGmailIsConnected() throws {
        XCTAssertTrue(GoogleUserData.marks(try found(), ledger: [], googleAccountIDs: [gmail], catalog: catalog))
    }

    /// What the scanner imports: each line marked from the inboxes that are connected, and the ledger not even
    /// read when no inbox is Gmail's.
    func testTheImportedLinesAreMarkedOnlyWhenAGmailInboxIsConnected() throws {
        let imapBox = MailboxAccount(id: imap, kind: .imap, address: "a@b.test", presetID: nil, host: "127.0.0.1", port: 1143, addedAt: Date())
        let gmailBox = MailboxAccount(id: gmail, kind: .gmail, address: "c@d.test", presetID: nil, host: nil, port: nil, addedAt: Date())
        var reads = 0
        let ledger = { reads += 1; return [self.receipt("a", sources: [self.gmail])] }

        let plain = GoogleUserData.lines(for: [try found()], accounts: [imapBox], catalog: catalog, ledger: ledger)
        XCTAssertEqual(plain.map(\.googleUserData), [false])
        XCTAssertEqual(reads, 0, "no Gmail inbox, no reason to read the ledger")

        let marked = GoogleUserData.lines(for: [try found()], accounts: [imapBox, gmailBox], catalog: catalog, ledger: ledger)
        XCTAssertEqual(marked.map(\.googleUserData), [true])
        XCTAssertEqual(marked.first?.name, "Netflix")
        XCTAssertEqual(reads, 1)
    }

    // MARK: From the line to the list to the server

    func testTheLineCarriesTheMarkOntoTheSubscription() {
        var line = TallyLine(name: "Netflix", category: "Entertainment", amount: 15.49, currency: "USD", isConfirmed: true, frequency: .monthly)
        XCTAssertFalse(line.subscription().googleUserData)
        line.googleUserData = true
        XCTAssertTrue(line.subscription().googleUserData)
    }

    func testTheMarkSurvivesBeingSavedOnThisIPhone() throws {
        let marked = Subscription(name: "Netflix", amount: 15.49, currency: "USD", googleUserData: true)
        let read = try JSONDecoder().decode(Subscription.self, from: JSONEncoder().encode(marked))
        XCTAssertTrue(read.googleUserData)
        // A copy saved before the mark existed reads as unmarked.
        var older = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(marked)) as? [String: Any])
        older.removeValue(forKey: "googleUserData")
        XCTAssertFalse(try JSONDecoder().decode(Subscription.self, from: JSONSerialization.data(withJSONObject: older)).googleUserData)
    }

    func testTheServerRowCarriesTheMarkOnlyWhenSet() throws {
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            SubscriptionRecord(from: Subscription(name: "Typed", amount: 5, currency: "USD")))) as? [String: Any])
        XCTAssertNil(plain["google_user_data"], "an unmarked row never names the column, so a server without it is never asked")

        let record = SubscriptionRecord(from: Subscription(name: "Netflix", amount: 15.49, currency: "USD", googleUserData: true))
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        XCTAssertEqual(sent["google_user_data"] as? Bool, true)
        XCTAssertTrue(record.toSubscription().googleUserData)
    }

    func testARowRefusedForTheUnknownColumnIsSentAgainWithoutIt() async throws {
        struct ColumnMissing: Error, CustomStringConvertible {
            var description: String { "Could not find the 'google_user_data' column of 'subscriptions' in the schema cache" }
        }
        var sent: [Bool?] = []
        let record = SubscriptionRecord(from: Subscription(name: "Netflix", amount: 15.49, currency: "USD", googleUserData: true))
        try await SupabaseSyncTransport.sendingWithoutUnknownMark(record) { row in
            sent.append(row.google_user_data)
            if row.google_user_data != nil { throw ColumnMissing() }
        }
        XCTAssertEqual(sent, [true, nil])
    }

    func testAnyOtherRefusalIsNotRetried() async {
        struct Offline: Error {}
        var attempts = 0
        let record = SubscriptionRecord(from: Subscription(name: "Netflix", amount: 15.49, currency: "USD", googleUserData: true))
        do {
            try await SupabaseSyncTransport.sendingWithoutUnknownMark(record) { _ in attempts += 1; throw Offline() }
            XCTFail("the refusal was swallowed")
        } catch {
            XCTAssertTrue(error is Offline)
        }
        XCTAssertEqual(attempts, 1)
    }

    func testTheMarkIsKeptWhenTheServersCopyLacksIt() {
        let mine = Subscription(name: "Netflix", amount: 15.49, currency: "USD", googleUserData: true)
        var theirs = mine
        theirs.googleUserData = false
        theirs.amount = 17.99
        let merged = SubscriptionSyncMerge.merge(server: [theirs], local: [mine], pending: [:], firstSyncForUser: false)
        XCTAssertEqual(merged.subscriptions.first?.amount, 17.99, "the server's copy is still the truth")
        XCTAssertEqual(merged.subscriptions.first?.googleUserData, true)
        // Sent up again: a row that first went to a server without the column went up unmarked, and
        // once the column exists the comparison would count it until its next edit.
        XCTAssertEqual(merged.backfill.map(\.id), [mine.id])
        XCTAssertEqual(merged.backfill.first?.googleUserData, true)
        XCTAssertEqual(merged.backfill.first?.amount, 17.99, "only the mark is added to the server's copy")
    }

    func testAMarkTheServerAlreadyHasSendsNothing() {
        let mine = Subscription(name: "Netflix", amount: 15.49, currency: "USD", nextBillingDate: Date(), googleUserData: true)
        let merged = SubscriptionSyncMerge.merge(server: [mine], local: [mine], pending: [:], firstSyncForUser: false)
        XCTAssertEqual(merged.backfill, [])
    }

    func testAGuestRowsMarkIsKeptWhenItJoinsTheAccountsRow() {
        let guest = Subscription(name: "Netflix", amount: 15.49, currency: "USD", googleUserData: true)
        let account = Subscription(name: "Netflix", amount: 15.49, currency: "USD")
        let merged = SubscriptionSyncMerge.merge(server: [account], local: [guest], pending: [:], firstSyncForUser: true)
        XCTAssertEqual(merged.subscriptions.map(\.id), [account.id])
        XCTAssertEqual(merged.subscriptions.first?.googleUserData, true)
        XCTAssertEqual(merged.backfill.map(\.id), [account.id], "the account's row is marked on the server too")
        XCTAssertEqual(merged.backfill.first?.googleUserData, true)
    }

    // MARK: "Use $X on your list"

    private func listedNetflix(amount: Decimal = 15.49) -> Subscription {
        Subscription(name: "Netflix", amount: amount, currency: "USD")
    }

    private func foundNetflix(amount: Decimal) throws -> FoundSubscription {
        let key = try XCTUnwrap(catalog.resolve(hint: nil, senderName: "Netflix", senderDomain: "netflix.com")?.key)
        return FoundSubscription(proven: ProvenSubscription(
            id: "\(key)|monthly|USD", name: "Netflix", merchantKey: key, category: nil, cancelURL: nil, amount: amount, currency: "USD",
            frequency: .monthly, lastChargeDate: nil, nextBillingDate: nil, status: .active, score: 90, tier: .confirmed,
            evidence: [], reasons: [], previousAmount: nil, trialEndsOn: nil))
    }

    private var gmailBox: MailboxAccount {
        MailboxAccount(id: gmail, kind: .gmail, address: "c@d.test", presetID: nil, host: nil, port: nil, addedAt: Date())
    }
    private var imapBox: MailboxAccount {
        MailboxAccount(id: imap, kind: .imap, address: "a@b.test", presetID: nil, host: "127.0.0.1", port: 1143, addedAt: Date())
    }

    /// The price read from Google's mail and put on an entry already listed makes that entry Google user
    /// data, exactly as importing it would.
    func testAPriceTakenFromGooglesMailMarksTheListedEntry() throws {
        let listed = listedNetflix()
        let found = try foundNetflix(amount: 17.99)
        let updated = GoogleUserData.listed(listed, updatedBy: found, accounts: [gmailBox], catalog: catalog,
                                            ledger: { [self.receipt("r1", sources: [self.gmail])] })
        XCTAssertEqual(updated.amount, 17.99)
        XCTAssertTrue(updated.googleUserData)
    }

    func testAPriceTakenFromAnotherInboxLeavesTheEntryUnmarked() throws {
        let listed = listedNetflix()
        let found = try foundNetflix(amount: 17.99)
        let updated = GoogleUserData.listed(listed, updatedBy: found, accounts: [imapBox], catalog: catalog,
                                            ledger: { [self.receipt("r1", sources: [self.imap])] })
        XCTAssertEqual(updated.amount, 17.99)
        XCTAssertFalse(updated.googleUserData)
    }

    func testAFindingWithNothingToGiveLeavesTheEntryAsItIs() throws {
        let listed = listedNetflix(amount: 17.99)
        let found = try foundNetflix(amount: 17.99)
        let updated = GoogleUserData.listed(listed, updatedBy: found, accounts: [gmailBox], catalog: catalog,
                                            ledger: { [self.receipt("r1", sources: [self.gmail])] })
        XCTAssertEqual(updated, listed, "nothing taken from Google's mail, so no mark")
    }
}

/// The importer: a line from Google's mail marks what it adds, and what it fills in on an entry already listed.
@MainActor
final class GoogleUserDataImportTests: XCTestCase {
    private let store = SubscriptionStore.shared
    private var sandbox: StoreSandbox!
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() async throws {
        sandbox = StoreSandbox()
        suiteName = "GoogleUserDataImportTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        CurrencyManager.shared.selectedCurrency = "USD"
        UserDefaults.standard.set(true, forKey: "debug_premium_override")
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        await sandbox.restore()
        sandbox = nil
    }

    private func line(_ name: String, google: Bool, anchor: Date? = nil) -> TallyLine {
        TallyLine(name: name, category: "Entertainment", amount: 15.49, currency: "USD", isConfirmed: true,
                  frequency: .monthly, anchor: anchor, googleUserData: google)
    }

    func testAnImportedLineFromGooglesMailIsMarkedAndOneFromElsewhereIsNot() async {
        _ = await TallyImporter.add([line("Netflix", google: true), line("Spotify", google: false)], into: store, defaults: defaults)
        XCTAssertEqual(store.subscriptions.first { $0.name == "Netflix" }?.googleUserData, true)
        XCTAssertEqual(store.subscriptions.first { $0.name == "Spotify" }?.googleUserData, false)
    }

    func testADateFilledFromGooglesMailMarksTheEntryAlreadyListed() async throws {
        _ = try await store.addSubscription(Subscription(name: "Netflix", amount: 15.49, currency: "USD", nextBillingDate: nil))
        let anchor = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 12))!
        let outcome = await TallyImporter.add([line("Netflix", google: true, anchor: anchor)], into: store, defaults: defaults)
        XCTAssertEqual(outcome.datesFilled, ["Netflix"])
        XCTAssertEqual(store.subscriptions.first?.googleUserData, true)
    }

    func testAnEntryAlreadyListedThatTakesNothingFromGoogleStaysUnmarked() async throws {
        let anchor = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 12))!
        _ = try await store.addSubscription(Subscription(name: "Netflix", amount: 15.49, currency: "USD", nextBillingDate: anchor))
        let outcome = await TallyImporter.add([line("Netflix", google: true, anchor: anchor)], into: store, defaults: defaults)
        XCTAssertEqual(outcome.alreadyListed, ["Netflix"])
        XCTAssertEqual(store.subscriptions.first?.googleUserData, false)
    }
}
