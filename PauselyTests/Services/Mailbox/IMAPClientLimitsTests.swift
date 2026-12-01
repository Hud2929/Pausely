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
}
