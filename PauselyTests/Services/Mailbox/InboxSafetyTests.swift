import XCTest
@testable import Pausely

/// What connecting and searching leave behind and start: no answer from a mail service is kept in a cache, two calls
/// at once start one search, a connect cancelled after the server took the password saves nothing, and a sign-in to
/// an inbox that is connected already says so. Against stand-ins only: `FakeMailAPI` plays Gmail and Microsoft,
/// `IMAPStandInServer` an IMAP server on this Mac.
@MainActor
final class InboxSafetyTests: XCTestCase {

    private var scanner: InboxScanner { InboxScanner.shared }
    private var tookOver = false
    private var server: IMAPStandInServer?

    override func setUp() async throws {
        // Never inboxes someone connected for real on this simulator (see `ProviderWorkflowTests.setUp`); the stand-ins
        // are in place before anything is disconnected, so no revoke reaches a real server.
        try XCTSkipIf(MailboxAccountStore.all().contains { !$0.address.hasSuffix(".test") }
                      || InboxScanner.shared.accounts.contains { !$0.address.hasSuffix(".test") },
                      "real inboxes are connected on this simulator")
        let messages = FixtureMailbox.load().messages
        FakeMailAPI.with { $0 = FakeMailAPI.State(); $0.messages = messages }
        MailboxHTTP.useStandIns([FakeMailAPI.self])
        tookOver = true
        await scanner.disconnectAll()
    }

    override func tearDown() async throws {
        server?.stop()
        server = nil
        guard tookOver else { return }
        await scanner.disconnectAll()
        MailboxHTTP.useStandIns([])
        tookOver = false
    }

    private func signedInTokens() -> OAuthSession.Tokens {
        FakeMailAPI.with { s in
            OAuthSession.Tokens(accessToken: FakeMailAPI.issueToken(&s), refreshToken: s.refreshToken, expiresAt: Date().addingTimeInterval(3_600))
        }
    }

    /// Every Keychain item the mail code holds, by name.
    private func mailSecrets() -> Set<String> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.pausely.app.mailbox",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]] else { return [] }
        return Set(list.compactMap { $0[kSecAttrAccount as String] as? String })
    }

    // MARK: - The session mail is read through

    /// Subjects, senders and whole messages are read through one session that keeps nothing: ephemeral, with no URL
    /// cache, and every answer loaded afresh. Through `URLSession.shared` they could be written to its cache on disk,
    /// while the app says it keeps "never the email itself".
    func testMailIsReadThroughASessionWithNoCache() async throws {
        let configuration = MailboxHTTP.session.configuration
        XCTAssertNil(configuration.urlCache)
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)

        // A stand-in in that session only (not registered for `URLSession.shared`) answers what the mail code asks:
        // so the code asks through that session. Its answer would allow caching; nothing holds it.
        MailboxHTTP.useStandIns([CacheableAnswer.self, FakeMailAPI.self])
        URLProtocol.unregisterClass(CacheableAnswer.self)
        let request = URLRequest(url: URL(string: "https://mail.invalid/messages/1")!)
        let data = try await MailboxHTTP.data(request, token: { "token" }, refresh: { "token" })
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "Subject: Your receipt")
        XCTAssertNil(URLCache.shared.cachedResponse(for: request))

        // And nothing in the mail code reaches for the shared session (sign-in tokens and revoking included).
        let mailbox = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Pausely/Services/Mailbox")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: mailbox, includingPropertiesForKeys: nil)?.allObjects as? [URL])
        XCTAssertGreaterThan(files.filter { $0.pathExtension == "swift" }.count, 10)
        for file in files where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            XCTAssertFalse(code.contains { $0.contains("URLSession.shared.") }, file.lastPathComponent)
        }
    }

    // MARK: - Searching

    /// Two calls at once (a connect's search and the page's, or two taps) start one search: the flag was set only when
    /// the search's task began, so a call in between started a second one beside it.
    func testTwoCallsAtOnceStartOneSearch() async throws {
        let one = await requestsOfAFirstSearch(callsAtOnce: 1)
        let two = await requestsOfAFirstSearch(callsAtOnce: 2)
        XCTAssertGreaterThan(one, 0)
        XCTAssertEqual(two, one, "two calls at once ask what one search asks")
        XCTAssertFalse(scanner.isScanning)
    }

    /// A freshly connected Gmail inbox searched by that many calls at once: the requests sent, counted by the profile,
    /// which each search reads once a pass.
    private func requestsOfAFirstSearch(callsAtOnce: Int) async -> Int {
        await scanner.disconnectAll()
        FakeMailAPI.with { s in let messages = s.messages; s = FakeMailAPI.State(); s.messages = messages }
        await scanner.connect { try await GmailMailboxProvider.finishConnect(signedInTokens()) }
        XCTAssertEqual(scanner.accounts.count, 1)
        FakeMailAPI.with { $0.log = [] }
        if callsAtOnce == 1 {
            await scanner.scanAll()
        } else {
            async let first: Void = scanner.scanAll()
            async let second: Void = scanner.scanAll()
            _ = await (first, second)
        }
        return FakeMailAPI.with { $0.log.filter { $0.hasSuffix("/gmail/v1/users/me/profile") }.count }
    }

    // MARK: - Connecting

    /// Cancel tapped while "Connecting…" shows, after the server took the password: no password in the Keychain and no
    /// inbox. Both used to be saved all the same.
    func testACancelledConnectSavesNothing() async throws {
        let server = try IMAPStandInServer { tag, command in
            if command.hasPrefix("LOGIN") { return .lines(["\(tag) OK [CAPABILITY IMAP4rev1] signed in"]) }
            if command.hasPrefix("LIST") { return .lines(["* LIST (\\HasNoChildren) \"/\" \"INBOX\"", "\(tag) OK LIST done"]) }
            return .silence  // the goodbye is not answered, so Cancel lands after the server said yes
        }
        self.server = server
        try await server.start()
        let secretsBefore = mailSecrets()
        let port = Int(server.port)
        let connect = Task {
            try await InboxScanner.shared.connectIMAP(address: "cancel@pausely.test", password: "app-pass-1234", preset: nil,
                                                       host: "127.0.0.1", port: port)
        }
        for _ in 0..<250 where !server.commands.contains("LOGOUT") { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(server.commands.contains("LOGOUT"), "signed in and listed: \(server.commands)")
        connect.cancel()
        do {
            _ = try await connect.value
            XCTFail("a cancelled connect must not finish")
        } catch {
            XCTAssertEqual(error as? MailboxError, .cancelled)
        }
        XCTAssertFalse(MailboxAccountStore.all().contains { $0.address == "cancel@pausely.test" })
        XCTAssertFalse(scanner.accounts.contains { $0.address == "cancel@pausely.test" })
        XCTAssertEqual(mailSecrets(), secretsBefore, "no password kept")
    }

    /// Microsoft's sign-in to an inbox that is connected already: still one inbox, and the scanner names it, so the
    /// page goes back to the inboxes, which say so. It stopped and sat on the sign-in page without a word.
    func testASignInToAnInboxAlreadyConnectedSaysSo() async {
        await scanner.connect { try await MicrosoftGraphProvider.finishConnect(signedInTokens()) }
        XCTAssertEqual(scanner.accounts.count, 1)
        XCTAssertNil(scanner.alreadyConnected)
        await scanner.connect { try await MicrosoftGraphProvider.finishConnect(signedInTokens()) }
        XCTAssertEqual(scanner.accounts.count, 1)
        XCTAssertEqual(scanner.alreadyConnected, "tester@example.test")
        XCTAssertNil(scanner.error)
        // The next sign-in starts with nothing said.
        await scanner.connect { throw MailboxError.cancelled }
        XCTAssertNil(scanner.alreadyConnected)
    }
}

/// Answers mail.invalid, and only that, with a message an ordinary session would be allowed to cache.
final class CacheableAnswer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "mail.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "message/rfc822", "Cache-Control": "max-age=3600"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
        client?.urlProtocol(self, didLoad: Data("Subject: Your receipt".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
