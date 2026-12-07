import XCTest
@testable import Pausely

/// Microsoft Graph and Gmail requests and responses, sign-in security, forged senders, and how receipts
/// from several inboxes are kept.
@MainActor
final class MailboxProvidersTests: XCTestCase {

    private let since = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01
    private var plan: InboxSearchPlan { InboxSearchPlan.standard(catalog: .builtin, since: since) }

    // MARK: Microsoft Graph

    func testGraphQueriesUseKQLWithoutPhrases() {
        let queries = MicrosoftGraphProvider.searchQueries(plan)
        XCTAssertTrue(queries.allSatisfy { $0.hasPrefix("received>=2026-01-01 AND (") && $0.hasSuffix(")") })
        XCTAssertTrue(queries.contains { $0.contains("from:netflix.com") })
        XCTAssertTrue(queries.contains { $0.contains("subject:receipt") })
        XCTAssertTrue(queries.contains { $0.contains("subject:領収書") })
        XCTAssertFalse(queries.contains { $0.contains("\"") }, "quotes inside $search break Graph queries")
        XCTAssertFalse(queries.contains { $0.contains("subject:free") }, "multi-word phrases are left out, not split")
    }

    func testGraphPagesDecode() throws {
        let json = """
        {"@odata.context":"x","value":[
          {"id":"AAMk1","subject":"Your Xbox Game Pass receipt","from":{"emailAddress":{"name":"Microsoft","address":"microsoft-noreply@microsoft.com"}},
           "receivedDateTime":"2026-10-12T15:04:05Z","internetMessageId":"<abc@microsoft.com>","bodyPreview":"Thanks","parentFolderId":"inbox1"},
          {"id":"AAMk2","@removed":{"reason":"deleted"}}
        ],"@odata.nextLink":"https://graph.microsoft.com/v1.0/me/messages?$skip=50","@odata.deltaLink":null}
        """
        let page = try JSONDecoder().decode(MicrosoftGraphProvider.GraphPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.value.count, 2)
        XCTAssertEqual(page.value[0].from?.emailAddress?.address, "microsoft-noreply@microsoft.com")
        XCTAssertNotNil(page.value[0].receivedDate)
        XCTAssertNotNil(page.value[1].removed)
        XCTAssertEqual(page.nextLink, "https://graph.microsoft.com/v1.0/me/messages?$skip=50")
    }

    func testMicrosoftSignInSettings() {
        let oauth = MicrosoftGraphProvider.oauth
        XCTAssertEqual(Set(oauth.scopes), ["offline_access", "User.Read", "Mail.Read"], "read-only mail access")
        XCTAssertEqual(oauth.authorizeURL.host, "login.microsoftonline.com")
        XCTAssertTrue(oauth.redirectURI.hasPrefix(oauth.callbackScheme + "://"))
    }

    // MARK: Gmail

    func testGmailQueriesCoverEveryPass() {
        let queries = GmailMailboxProvider.searchQueries(plan)
        XCTAssertEqual(queries.first, "category:purchases after:2026/01/01")
        XCTAssertTrue(queries.contains { $0.hasPrefix("from:(") && $0.contains("netflix.com") })
        XCTAssertTrue(queries.contains { $0.contains("\"free trial\"") })
        XCTAssertTrue(queries.allSatisfy { $0.contains("after:2026/01/01") })
    }

    func testGmailSignInIsReadOnly() {
        XCTAssertEqual(GmailMailboxProvider.oauth.scopes, ["https://www.googleapis.com/auth/gmail.readonly"])
    }

    func testGmailMetadataDecodes() throws {
        let json = """
        {"id":"18f","internalDate":"1791000000000","labelIds":["CATEGORY_PURCHASES","INBOX"],"snippet":"Receipt",
         "payload":{"headers":[{"name":"From","value":"Spotify <no-reply@spotify.com>"},{"name":"Message-ID","value":"<X@spotify.com>"},{"name":"from","value":"later"}]}}
        """
        let detail = try JSONDecoder().decode(GmailMailboxProvider.MessageDetail.self, from: Data(json.utf8))
        XCTAssertEqual(detail.headerMap["from"], "Spotify <no-reply@spotify.com>", "first header wins")
        XCTAssertEqual(detail.receivedDate, Date(timeIntervalSince1970: 1_791_000_000))
    }

    // MARK: Sign-in security

    /// RFC 7636 appendix B.
    func testPKCEChallengeMatchesTheStandard() {
        XCTAssertEqual(OAuthSession.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testRandomValuesAreURLSafeAndUnique() {
        let a = OAuthSession.randomURLSafe(bytes: 32), b = OAuthSession.randomURLSafe(bytes: 32)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.count, 43)
        XCTAssertNil(a.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")))
    }

    func testFormBodiesAreEncoded() {
        let body = OAuthSession.formEncode(["code": "4/0Ab+c d&e=f", "grant_type": "authorization_code"])
        XCTAssertEqual(body, "code=4%2F0Ab%2Bc%20d%26e%3Df&grant_type=authorization_code")
    }

    func testTokensKnowWhenTheyExpire() {
        XCTAssertTrue(OAuthSession.Tokens(accessToken: "a", refreshToken: nil, expiresAt: Date().addingTimeInterval(600)).isFresh)
        XCTAssertFalse(OAuthSession.Tokens(accessToken: "a", refreshToken: nil, expiresAt: Date().addingTimeInterval(30)).isFresh)
    }

    /// The wait before retrying a throttled request goes straight into a sleep that crashes on a
    /// negative number, so whatever the server sends has to come out between 0 and 30 seconds.
    func testRetryDelayStaysBetweenZeroAndThirtySeconds() {
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: "12", attempt: 1), 12)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: " 2.5 ", attempt: 1), 2.5)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: "-1", attempt: 1), 0)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: "86400", attempt: 1), 30)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: "inf", attempt: 2), 8, "not a usable number: the usual back-off")
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: "nan", attempt: 2), 8)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: "Wed, 21 Oct 2026 07:28:00 GMT", attempt: 3), 16, "a date is not seconds")
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: nil, attempt: 1), 4)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: nil, attempt: 2), 8)
        XCTAssertEqual(MailboxHTTP.retryDelay(retryAfter: nil, attempt: 3), 16)
    }

    /// What a pacing caller is handed as the server's Retry-After: seconds between 0 and 30, or nil when
    /// there is no number to go by, so its own back-off applies.
    func testRetryAfterSeconds_isANumberWithinThirtyOrNothing() {
        XCTAssertEqual(MailboxHTTP.retryAfterSeconds("7"), 7)
        XCTAssertEqual(MailboxHTTP.retryAfterSeconds(" 2.5 "), 2.5)
        XCTAssertEqual(MailboxHTTP.retryAfterSeconds("-3"), 0)
        XCTAssertEqual(MailboxHTTP.retryAfterSeconds("86400"), 30)
        XCTAssertNil(MailboxHTTP.retryAfterSeconds(nil))
        XCTAssertNil(MailboxHTTP.retryAfterSeconds("inf"))
        XCTAssertNil(MailboxHTTP.retryAfterSeconds("nan"))
        XCTAssertNil(MailboxHTTP.retryAfterSeconds("Wed, 21 Oct 2026 07:28:00 GMT"), "a date is not seconds")
    }

    // MARK: Pacing a rate-limited API (Gmail)

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func gmailPace() -> RequestPace {
        RequestPace(fastestGap: GmailMailboxProvider.minimumGap, slowestGap: GmailMailboxProvider.slowestGap, stallLimit: 120)
    }

    /// Gmail's refusals of 2026-12-05 named "Units per minute per user" once a rolling minute held about
    /// 300 header reads. The steady pace is 200 a minute, one start every 0.3 s however many ask at once.
    func testPace_spacesStartsAtTwoHundredAMinute() {
        var pace = gmailPace()
        XCTAssertEqual(pace.perMinute, 200, accuracy: 0.001)
        let starts = (0..<4).map { _ in pace.book(now: start).timeIntervalSince(start) }
        for (got, want) in zip(starts, [0, 0.3, 0.6, 0.9]) { XCTAssertEqual(got, want, accuracy: 0.0001) }
        XCTAssertEqual(pace.book(now: start + 10), start + 10, "a quiet stretch is not owed as a burst")

        // A whole message costs about two header reads of Google's units: it takes two places, 100 a minute.
        var whole = gmailPace()
        XCTAssertEqual(GmailMailboxProvider.wholeMessageCost, 2)
        let wholeStarts = (0..<3).map { _ in whole.book(now: start, cost: GmailMailboxProvider.wholeMessageCost).timeIntervalSince(start) }
        for (got, want) in zip(wholeStarts, [0, 0.6, 1.2]) { XCTAssertEqual(got, want, accuracy: 0.0001) }
        XCTAssertEqual(whole.book(now: start).timeIntervalSince(start), 1.8, accuracy: 0.0001, "a header read after them")
    }

    /// One refusal holds back every new start, not only the refused request's: two seconds without a
    /// Retry-After, the server's own (at most 30) with one. A start booked before the hold waits it out too.
    func testPace_aRefusalHoldsEveryNewStart() {
        var pace = gmailPace()
        _ = pace.book(now: start)
        let bookedEarlier = pace.book(now: start)
        XCTAssertEqual(pace.refused(now: start + 0.1, retryAfter: nil), 2, accuracy: 0.0001)
        XCTAssertTrue(pace.isHeld(at: bookedEarlier), "booked before the hold, it waits it out")
        XCTAssertEqual(pace.book(now: start + 0.2).timeIntervalSince(start), 2.1, accuracy: 0.0001)
        XCTAssertFalse(pace.isHeld(at: start + 2.1))

        var asked = gmailPace()
        XCTAssertEqual(asked.refused(now: start, retryAfter: 7), 7)
        XCTAssertEqual(asked.book(now: start + 1), start + 7)
        var tooLong = gmailPace()
        XCTAssertEqual(tooLong.refused(now: start, retryAfter: 600), 30, "never more than 30 seconds")
    }

    /// The requests already in flight when Google first refuses are refused too. They wait in the same
    /// hold and slow the pace once, not once each; only a longer Retry-After lengthens the hold.
    func testPace_refusalsInsideAHoldSlowItOnce() {
        var pace = gmailPace()
        pace.refused(now: start, retryAfter: nil)
        XCTAssertEqual(pace.gap, 0.4, accuracy: 0.0001, "a quarter slower: 150 a minute")
        for step in 1...9 { pace.refused(now: start + Double(step) * 0.05, retryAfter: nil) }
        XCTAssertEqual(pace.gap, 0.4, accuracy: 0.0001)
        XCTAssertEqual(pace.holdUntil, start + 2)
        XCTAssertEqual(pace.holdsInARow, 1)
        pace.refused(now: start + 1, retryAfter: 5)
        XCTAssertEqual(pace.holdUntil, start + 6, "a longer Retry-After lengthens the hold")
        XCTAssertEqual(pace.gap, 0.4, accuracy: 0.0001)
    }

    /// Holds in a row wait longer each time (2, 4, 8, 16, then 30 s) and slow the pace to two a second at
    /// the slowest. Answers bring it back to 200 a minute, never faster, and start the back-off over.
    func testPace_backsOffAndComesBack() {
        var pace = gmailPace()
        var now = start
        var waits: [TimeInterval] = []
        for _ in 0..<6 {
            let wait = pace.refused(now: now, retryAfter: nil)
            waits.append(wait)
            now += wait
        }
        XCTAssertEqual(waits, [2, 4, 8, 16, 30, 30])
        XCTAssertEqual(pace.gap, 0.5, accuracy: 0.0001, "never slower than two a second")
        for _ in 0..<(RequestPace.answersPerStep - 1) { pace.answered(now: now) }
        XCTAssertEqual(pace.gap, 0.5, accuracy: 0.0001, "a step back needs \(RequestPace.answersPerStep) answers")
        for _ in 0..<(RequestPace.answersPerStep * 10) { pace.answered(now: now) }
        XCTAssertEqual(pace.gap, 0.3, accuracy: 0.0001, "back to 200 a minute, never faster")
        XCTAssertEqual(pace.holdsInARow, 0)
        XCTAssertEqual(pace.refused(now: now, retryAfter: nil), 2, "answers start the back-off over")
    }

    /// A search gives up as throttled only after two minutes of refusals with nothing answered: not for one
    /// request refused many times while others get through, and not for a quiet stretch with no refusals.
    func testPace_givesUpOnlyAfterTwoMinutesWithNothingAnswered() {
        var pace = gmailPace()
        XCTAssertFalse(pace.hasStalled(now: start + 600), "quiet is not stalled")
        pace.refused(now: start, retryAfter: nil)
        pace.refused(now: start + 100, retryAfter: nil)
        XCTAssertFalse(pace.hasStalled(now: start + 119))
        XCTAssertTrue(pace.hasStalled(now: start + 120))
        pace.answered(now: start + 110)
        XCTAssertFalse(pace.hasStalled(now: start + 200), "an answer: the search is moving")
        pace.refused(now: start + 215, retryAfter: nil)
        XCTAssertFalse(pace.hasStalled(now: start + 334))
        XCTAssertTrue(pace.hasStalled(now: start + 335), "counted from the first refusal after the last answer")
    }

    // MARK: Forged senders

    private func email(from: String, authentication: String?) -> RawEmail {
        var headers: [String: String] = [:]
        if let authentication { headers["authentication-results"] = authentication }
        return RawEmail(id: UUID().uuidString, date: Date(), from: from, subject: "Your Netflix receipt",
                        bodyText: "Thanks for your payment of $15.49. Your membership renews monthly on the 14th. Total charged $15.49.",
                        bodyHTML: nil, headers: headers, labelIds: [])
    }

    func testForgedBrandReceiptsAreFlaggedAndIgnored() throws {
        let forged = try XCTUnwrap(EmailSignalExtractor.extract(email(
            from: "Netflix <billing@netflix.com>",
            authentication: "mx.google.com; dkim=fail header.d=netflix.com; spf=fail smtp.mailfrom=evil.example; dmarc=fail (p=REJECT) header.from=netflix.com")))
        XCTAssertEqual(forged.signal.spoofSuspected, true)

        let genuine = try XCTUnwrap(EmailSignalExtractor.extract(email(
            from: "Netflix <info@account.netflix.com>",
            authentication: "mx.google.com; dkim=pass header.i=@netflix.com header.s=s1; spf=pass smtp.mailfrom=bounces.netflix.com; dmarc=pass")))
        XCTAssertNil(genuine.signal.spoofSuspected)

        let unknown = try XCTUnwrap(EmailSignalExtractor.extract(email(from: "Netflix <info@netflix.com>", authentication: nil)))
        XCTAssertNil(unknown.signal.spoofSuspected, "no verdict recorded is not proof of forgery")

        // A small company sending through an email service isn't a forgery just because it's unaligned.
        let small = try XCTUnwrap(EmailSignalExtractor.extract(email(
            from: "SmallCo <billing@smallco.io>",
            authentication: "mx.google.com; dkim=pass header.d=mailgun.org; spf=pass smtp.mailfrom=mg.mailgun.org")))
        XCTAssertNil(small.signal.spoofSuspected)

        let report = SubscriptionIntelligenceEngine().analyze(signals: [forged.signal])
        XCTAssertTrue(report.subscriptions.isEmpty, "a forged receipt alone proves nothing")
    }

    func testUnverifiedDKIMSignatureHeaderIsNotTrusted() {
        let intel = HeaderIntel.analyze(headers: ["dkim-signature": "v=1; a=rsa-sha256; d=netflix.com; s=x; b=forged"])
        XCTAssertNil(intel.authenticatedDomain)
    }

    // MARK: Several inboxes

    private func signal(_ id: String, sources: [String]?) -> ReceiptSignal {
        ReceiptSignal(id: id, date: Date(), senderDomain: "netflix.com", senderName: "Netflix", merchantHint: nil,
                      platform: "direct", kind: .charge, amount: 15.49, currency: "USD", cadenceHint: .monthly,
                      trialDays: nil, renewalLanguage: true, oneTimeLanguage: false, promotional: false, sources: sources)
    }

    func testSameReceiptInTwoInboxesIsOneFactWithBothSources() {
        let merged = ReceiptLedger.merge([signal("m1@netflix.com", sources: ["B"])],
                                         into: [signal("m1@netflix.com", sources: ["A"])])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.sources, ["A", "B"])
    }

    /// The file of facts is readable only while the iPhone is unlocked. A scan that finished after it
    /// locked used to read "nothing", add its few facts to that, and save: up to three years of
    /// history replaced by one scan's worth.
    func testFactsThatCannotBeReadAreNotWrittenOver() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("receipt_ledger.json")

        XCTAssertEqual(ReceiptLedger.read(from: file), .nothingYet)
        XCTAssertEqual(ReceiptLedger.add([signal("first@x.com", sources: ["A"])], to: file).map(\.id), ["first@x.com"])
        XCTAssertEqual(ReceiptLedger.add([signal("second@x.com", sources: ["A"])], to: file).map(\.id).sorted(),
                       ["first@x.com", "second@x.com"])

        // Stand-in for a locked iPhone: the file is there and reading it is refused.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        XCTAssertEqual(ReceiptLedger.read(from: file), .unreadable)
        let thisScan = ReceiptLedger.add([signal("third@x.com", sources: ["A"])], to: file)
        XCTAssertEqual(thisScan.map(\.id), ["third@x.com"], "the scan still has what it found")
        XCTAssertTrue(ReceiptLedger.load(from: file).isEmpty, "and shows nothing rather than guessing")

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertEqual(ReceiptLedger.load(from: file).map(\.id).sorted(), ["first@x.com", "second@x.com"],
                       "what couldn't be read was not written over")
    }

    func testDisconnectingKeepsReceiptsAnotherInboxStillHas() {
        // A file of its own: on the app's ledger this test erased the receipts of a real inbox
        // connected on the simulator (2026-11-22).
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-\(UUID().uuidString).json")
        ReceiptLedger.save([signal("shared@x.com", sources: ["A", "B"]), signal("onlyA@x.com", sources: ["A"]),
                            signal("legacy@x.com", sources: nil)], to: file)
        defer { ReceiptLedger.clear(at: file) }
        let kept = ReceiptLedger.removeSource("A", remainingAccounts: 1, at: file)
        XCTAssertEqual(Set(kept.map(\.id)), ["shared@x.com", "legacy@x.com"])
        XCTAssertEqual(kept.first { $0.id == "shared@x.com" }?.sources, ["B"])
        XCTAssertTrue(ReceiptLedger.removeSource("B", remainingAccounts: 0, at: file).isEmpty, "the last inbox takes everything")
    }

    func testTriageReadsKnownBillersFirstAndEachReceiptOnce() {
        let old = Date(timeIntervalSince1970: 1_780_000_000), new = Date(timeIntervalSince1970: 1_790_000_000)
        let summaries = [
            MessageSummary(ref: MessageRef(id: "1"), from: "Shop <orders@unknownshop.com>", subject: "Your receipt", receivedDate: new, messageID: "a@x"),
            MessageSummary(ref: MessageRef(id: "2"), from: "Netflix <info@netflix.com>", subject: "Your receipt", receivedDate: old, messageID: "b@x"),
            MessageSummary(ref: MessageRef(id: "3", folder: "Archive"), from: "Netflix <info@netflix.com>", subject: "Your receipt", receivedDate: old, messageID: "b@x"),
            MessageSummary(ref: MessageRef(id: "4"), from: "Friend <amy@gmail.com>", subject: "Dinner Friday?", receivedDate: new, messageID: "c@x")
        ]
        let wanted = InboxScanner.triage(summaries, catalog: .builtin)
        XCTAssertEqual(wanted.map(\.ref.id), ["2", "1"])
    }

    // MARK: Signing in

    func testICloudSignsInWithTheNamePartFirst_asAppleDocuments() {
        func account(_ address: String, preset: String?) -> MailboxAccount {
            MailboxAccount(id: "t", kind: .imap, address: address, presetID: preset, host: "imap.example.com", port: 993, addedAt: Date())
        }
        XCTAssertEqual(IMAPMailboxProvider.loginNames(for: account("jordan@icloud.com", preset: "icloud")), ["jordan", "jordan@icloud.com"])
        XCTAssertEqual(IMAPMailboxProvider.loginNames(for: account("jordan@yahoo.com", preset: "yahoo")), ["jordan@yahoo.com"])
        XCTAssertEqual(IMAPMailboxProvider.loginNames(for: account("jordan@example.org", preset: nil)), ["jordan@example.org"])
    }
}
