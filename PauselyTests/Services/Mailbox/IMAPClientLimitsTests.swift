import XCTest
@testable import Pausely

/// The IMAP client's limits, against a server on this Mac that misbehaves on purpose (`IMAPStandInServer`). A command's
/// deadline used to be looked at only between whole answers, so a server sending a byte now and then held the search
/// open for good; and up to 5,000 answers of 8 MB each were kept. Each limit now ends the command with the error the
/// client already had for it.
final class IMAPClientLimitsTests: XCTestCase {

    private var server: IMAPStandInServer?

    override func tearDown() {
        server?.stop()
        server = nil
        super.tearDown()
    }

    /// Connected to a stand-in. The waits are generous: a Mac busy with other builds answered its own greeting late.
    private func connectedClient(deadline: TimeInterval = 60,
                                 answer: @escaping (String, String) -> IMAPStandInServer.Answer) async throws -> IMAPClient {
        let server = try IMAPStandInServer(answer: answer)
        self.server = server
        try await server.start()
        var configuration = IMAPClient.Configuration(host: "127.0.0.1")
        configuration.port = server.port
        configuration.allowsInsecureLocalhost = true
        configuration.commandTimeout = 5
        configuration.commandDeadline = deadline
        configuration.maxCommandBytes = 64 * 1024
        let client = IMAPClient(configuration)
        try await client.connect()
        return client
    }

    /// A folder list that never ends, a byte every quarter second (each well inside the wait for the next piece).
    func testAnAnswerThatNeverEndsStopsAtTheCommandsDeadline() async throws {
        let client = try await connectedClient(deadline: 8) { _, command in command.hasPrefix("LIST") ? .trickle("* LIST (") : .silence }
        let started = Date()
        do {
            _ = try await client.listFolders()
            XCTFail("an answer that never ends must not hold the command open")
        } catch {
            XCTAssertEqual(error as? MailboxError, .network(L10n.string("The server took too long to answer.")))
        }
        // Stopped at the command's deadline of 8 seconds, not left to run: without it, it never ended.
        XCTAssertLessThan(Date().timeIntervalSince(started), 20)
        // The connection went with it: the goodbye does not wait on that server for another deadline.
        let closing = Date()
        await client.logout()
        XCTAssertLessThan(Date().timeIntervalSince(closing), 2)
        XCTAssertFalse(server?.commands.contains("LOGOUT") ?? true, "nothing more is sent to it")
    }

    /// A hundred folders of a kilobyte each, against a command that may hold 64 KB: refused, not kept.
    func testAnAnswerTooBigToKeepIsRefused() async throws {
        let name = String(repeating: "f", count: 1_000)
        let client = try await connectedClient { tag, command in
            guard command.hasPrefix("LIST") else { return .silence }
            return .lines((0..<100).map { "* LIST () \"/\" \"\(name)-\($0)\"" } + ["\(tag) OK LIST done"])
        }
        do {
            _ = try await client.listFolders()
            XCTFail("100 KB is more than the command may hold")
        } catch {
            XCTAssertEqual(error as? MailboxError, .server(L10n.string("The server sent more data than expected.")))
        }
        await client.logout()
        XCTAssertFalse(server?.commands.contains("LOGOUT") ?? true, "the connection was dropped with what was left of that answer")
    }

    /// An ordinary answer, inside both limits, is read as before.
    func testAnOrdinaryAnswerIsReadWhole() async throws {
        let client = try await connectedClient { tag, command in
            guard command.hasPrefix("LIST") else { return .silence }
            return .lines((0..<10).map { "* LIST (\\HasNoChildren) \"/\" \"Folder \($0)\"" } + ["\(tag) OK LIST done"])
        }
        let folders = try await client.listFolders()
        XCTAssertEqual(folders.map(\.name), (0..<10).map { "Folder \($0)" })
        await client.cancel()
    }

    /// Multiple raw bodies in one folder are fetched in a single batched read-only `UID FETCH` round-trip.
    @MainActor
    func testBatchedRawMessagesFetchesMultipleBodiesInOneRoundTrip() async throws {
        let body1 = "From: a@netflix.com\r\nSubject: Receipt 1\r\n\r\n$15.49"
        let body2 = "From: b@spotify.com\r\nSubject: Receipt 2\r\n\r\n$11.99"
        let body3 = "From: c@apple.com\r\nSubject: Receipt 3\r\n\r\n$2.99"
        let server = try IMAPStandInServer { tag, command in
            if command.hasPrefix("LOGIN") { return .lines(["\(tag) OK LOGIN"]) }
            if command.hasPrefix("LIST") { return .lines(["* LIST (\\HasNoChildren) \"/\" \"INBOX\"", "\(tag) OK LIST"]) }
            if command.hasPrefix("EXAMINE") { return .lines(["* 3 EXISTS", "* OK [UIDVALIDITY 1]", "* OK [UIDNEXT 4]", "\(tag) OK EXAMINE"]) }
            if command.hasPrefix("UID FETCH 1:3") {
                return .lines([
                    "* 1 FETCH (UID 1 BODY[] {\(body1.utf8.count)}\r\n\(body1))",
                    "* 2 FETCH (UID 2 BODY[] {\(body2.utf8.count)}\r\n\(body2))",
                    "* 3 FETCH (UID 3 BODY[] {\(body3.utf8.count)}\r\n\(body3))",
                    "\(tag) OK FETCH"
                ])
            }
            if command.hasPrefix("LOGOUT") { return .lines(["* BYE", "\(tag) OK LOGOUT"]) }
            return .lines(["\(tag) NO unexpected \(command)"])
        }
        self.server = server
        try await server.start()

        let account = MailboxAccount(id: "batch-test", kind: .imap, address: "u@example.test",
                                     presetID: nil, host: "127.0.0.1", port: Int(server.port), addedAt: Date())
        let provider = IMAPMailboxProvider(account: account, password: "pw", allowsInsecureLocalhost: true)
        try await provider.open()
        let refs = [MessageRef(id: "1", folder: "INBOX"), MessageRef(id: "2", folder: "INBOX"), MessageRef(id: "3", folder: "INBOX")]
        let fetched = try await provider.rawMessages(refs)
        await provider.close()

        XCTAssertEqual(fetched[refs[0]], Data(body1.utf8))
        XCTAssertEqual(fetched[refs[1]], Data(body2.utf8))
        XCTAssertEqual(fetched[refs[2]], Data(body3.utf8))
        let fetchCommands = server.commands.filter { $0.hasPrefix("UID FETCH") }
        XCTAssertEqual(fetchCommands.count, 1, "all three bodies fetched in one IMAP round-trip")
        XCTAssertTrue(fetchCommands[0].contains("BODY.PEEK[]"))
    }

    /// If a server refuses a multi-UID body fetch, the provider falls back to one-by-one fetches and loses nothing.
    @MainActor
    func testBatchedRawMessagesFallsBackToSingleFetchWhenServerRefusesBatch() async throws {
        let body1 = "From: a@netflix.com\r\nSubject: Receipt 1\r\n\r\n$15.49"
        let body2 = "From: b@spotify.com\r\nSubject: Receipt 2\r\n\r\n$11.99"
        let server = try IMAPStandInServer { tag, command in
            if command.hasPrefix("LOGIN") { return .lines(["\(tag) OK LOGIN"]) }
            if command.hasPrefix("LIST") { return .lines(["* LIST (\\HasNoChildren) \"/\" \"INBOX\"", "\(tag) OK LIST"]) }
            if command.hasPrefix("EXAMINE") { return .lines(["* 2 EXISTS", "* OK [UIDVALIDITY 1]", "* OK [UIDNEXT 3]", "\(tag) OK EXAMINE"]) }
            if command.hasPrefix("UID FETCH 1:2") { return .lines(["\(tag) NO multi-fetch unsupported"]) }
            if command.hasPrefix("UID FETCH 1 ") { return .lines(["* 1 FETCH (UID 1 BODY[] {\(body1.utf8.count)}\r\n\(body1))", "\(tag) OK FETCH"]) }
            if command.hasPrefix("UID FETCH 2 ") { return .lines(["* 2 FETCH (UID 2 BODY[] {\(body2.utf8.count)}\r\n\(body2))", "\(tag) OK FETCH"]) }
            if command.hasPrefix("LOGOUT") { return .lines(["* BYE", "\(tag) OK LOGOUT"]) }
            return .lines(["\(tag) NO unexpected \(command)"])
        }
        self.server = server
        try await server.start()

        let account = MailboxAccount(id: "fallback-test", kind: .imap, address: "u@example.test",
                                     presetID: nil, host: "127.0.0.1", port: Int(server.port), addedAt: Date())
        let provider = IMAPMailboxProvider(account: account, password: "pw", allowsInsecureLocalhost: true)
        try await provider.open()
        let refs = [MessageRef(id: "1", folder: "INBOX"), MessageRef(id: "2", folder: "INBOX")]
        let fetched = try await provider.rawMessages(refs)
        await provider.close()

        XCTAssertEqual(fetched[refs[0]], Data(body1.utf8))
        XCTAssertEqual(fetched[refs[1]], Data(body2.utf8))
    }
}
