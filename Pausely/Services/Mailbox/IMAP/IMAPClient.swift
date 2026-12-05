import Foundation
@preconcurrency import Network
@preconcurrency import Dispatch

/// A minimal, read-only IMAP client (RFC 3501) over TLS. It can sign in, list folders, open a folder
/// read-only (EXAMINE), search, and fetch with BODY.PEEK, so it never marks mail as read or changes anything.
/// Commands run one at a time. Passwords are never logged or included in errors.
actor IMAPClient {
    struct Configuration {
        var host: String
        var port: UInt16 = 993
        /// The longest wait for the next piece of an answer.
        var commandTimeout: TimeInterval = 40
        /// The longest a whole command may take, its answer included, however steadily a server keeps sending.
        var commandDeadline: TimeInterval = 160
        /// The most one command's answer may hold. A message is fetched at most 6 MB at a time and a batch of
        /// headers is a few hundred KB; a server sending more is refused rather than kept in memory.
        var maxCommandBytes = 32 * 1024 * 1024
        /// DEBUG only: plain TCP to localhost, for the end-to-end test server. Ignored in release builds
        /// and for any other host.
        var allowsInsecureLocalhost = false

        var usesPlainTCP: Bool {
            #if DEBUG
            return allowsInsecureLocalhost && (host == "127.0.0.1" || host == "localhost")
            #else
            return false
            #endif
        }
    }

    let configuration: Configuration
    private var connection: NWConnection?
    private var buffer: [UInt8] = []
    private var bufferOffset = 0
    private var tagCounter = 0
    private var busy = false
    private(set) var capabilities: Set<String> = []
    private(set) var selectedFolder: String?

    init(_ configuration: Configuration) {
        self.configuration = configuration
    }

    // MARK: - Session

    func connect() async throws {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters: NWParameters
        if configuration.usesPlainTCP {
            parameters = NWParameters(tls: nil, tcp: tcp)
        } else {
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            parameters = NWParameters(tls: tls, tcp: tcp)
        }
        guard let port = NWEndpoint.Port(rawValue: configuration.port) else { throw MailboxError.notConfigured(L10n.string("That port number isn't valid.")) }
        let connection = NWConnection(host: NWEndpoint.Host(configuration.host), port: port, using: parameters)
        self.connection = connection
        try await withTaskCancellationHandler {
            try await Self.waitUntilReady(connection, timeout: configuration.commandTimeout)
        } onCancel: {
            connection.cancel()
        }

        var greetingBytes = 0
        let greeting = try await readResponse(until: Date().addingTimeInterval(configuration.commandDeadline), counting: &greetingBytes)
        switch greeting.status {
        case "OK", "PREAUTH": break
        case "BYE": throw MailboxError.server(greeting.text.isEmpty ? L10n.string("The server closed the connection.") : greeting.text)
        default: throw MailboxError.server(L10n.string("Unexpected greeting from the mail server."))
        }
        if greeting.code.first?.uppercased() == "CAPABILITY" {
            capabilities = Set(greeting.code.dropFirst().map { $0.uppercased() })
        } else {
            try await refreshCapabilities()
        }
    }

    func refreshCapabilities() async throws {
        let result = try await run([.raw("CAPABILITY")])
        for response in result.untagged where response.status == "CAPABILITY" {
            capabilities = Set(response.tokens.compactMap { $0.text?.uppercased() })
        }
        updateCapabilities(from: result.tagged)
    }

    func login(user: String, password: String) async throws {
        do {
            if capabilities.contains("LOGINDISABLED") {
                guard capabilities.contains("AUTH=PLAIN"), capabilities.contains("SASL-IR") else {
                    throw MailboxError.insecure(L10n.string("This server doesn't allow a secure password sign-in."))
                }
                let token = Data("\u{0}\(user)\u{0}\(password)".utf8).base64EncodedString()
                let result = try await run([.raw("AUTHENTICATE PLAIN " + token)], sensitive: true)
                updateCapabilities(from: result.tagged)
            } else {
                let result = try await run([.raw("LOGIN"), .string(user), .string(password)], sensitive: true)
                updateCapabilities(from: result.tagged)
            }
        } catch MailboxError.server(let detail) {
            throw MailboxError.authFailed(Self.friendlyAuthMessage(detail))
        }
        if !capabilities.contains("IMAP4REV1") && !capabilities.contains("IMAP4REV2") {
            try await refreshCapabilities()
        }
    }

    func listFolders() async throws -> [IMAPParser.Folder] {
        let result = try await run([.raw("LIST"), .string(""), .string("*")])
        return result.untagged.compactMap(IMAPParser.folder)
    }

    struct FolderStatus: Equatable {
        var exists: Int = 0
        var uidValidity: UInt32?
        var uidNext: UInt32?
    }

    /// Opens a folder read-only.
    func examine(_ folder: String) async throws -> FolderStatus {
        let result = try await run([.raw("EXAMINE"), .string(folder)])
        var status = FolderStatus()
        for response in result.untagged {
            if response.status == "EXISTS", let count = response.number { status.exists = Int(count) }
            if response.code.count >= 2 {
                let value = UInt32(response.code[1])
                if response.code[0].uppercased() == "UIDVALIDITY" { status.uidValidity = value }
                if response.code[0].uppercased() == "UIDNEXT" { status.uidNext = value }
            }
        }
        selectedFolder = folder
        return status
    }

    func uidSearch(_ key: IMAPSearchKey) async throws -> [UInt32] {
        var arguments: [IMAPArgument] = [.raw("UID SEARCH")]
        if key.needsUTF8 { arguments.append(.raw("CHARSET UTF-8")) }
        arguments += key.arguments
        let result = try await run(arguments)
        return result.untagged.flatMap(IMAPParser.searchResults)
    }

    /// `items` is the FETCH attribute list, e.g. "(UID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])".
    /// Only PEEK forms are allowed, so fetching never marks mail as read.
    func uidFetch(_ uids: [UInt32], items: String) async throws -> [IMAPParser.FetchItem] {
        guard !uids.isEmpty else { return [] }
        precondition(!items.uppercased().contains("BODY[") || items.uppercased().contains("BODY.PEEK["),
                     "Use BODY.PEEK so fetching never marks mail as read")
        let set = Self.sequenceSet(uids)
        let result = try await run([.raw("UID FETCH \(set) \(items)")])
        return result.untagged.compactMap(IMAPParser.fetchItem)
    }

    func logout() async {
        if connection != nil { _ = try? await run([.raw("LOGOUT")]) }
        cancel()
    }

    func cancel() {
        connection?.cancel()
        connection = nil
        buffer.removeAll()
        bufferOffset = 0
        selectedFolder = nil
    }

    // MARK: - Command loop

    private struct CommandResult {
        var untagged: [IMAPResponse]
        var tagged: IMAPResponse
    }

    private func run(_ arguments: [IMAPArgument], sensitive: Bool = false) async throws -> CommandResult {
        guard !busy else { throw MailboxError.server(L10n.string("Another command is still running.")) }
        busy = true
        defer { busy = false }
        guard connection != nil else { throw MailboxError.network(L10n.string("Not connected.")) }

        tagCounter += 1
        let tag = "P\(tagCounter)"
        var line = Data((tag + " ").utf8)
        let literalPlus = capabilities.contains("LITERAL+")
        var untagged: [IMAPResponse] = []
        let maxUntagged = 5_000
        let deadline = Date().addingTimeInterval(configuration.commandDeadline)
        var received = 0

        for (index, argument) in arguments.enumerated() {
            if index > 0 { line.append(32) }
            switch argument {
            case .raw(let text):
                line.append(contentsOf: Array(text.utf8))
            case .string(let value):
                if IMAPArgument.needsLiteral(value) {
                    let bytes = Array(value.utf8)
                    line.append(contentsOf: Array("{\(bytes.count)\(literalPlus ? "+" : "")}\r\n".utf8))
                    if !literalPlus {
                        try await send(line)
                        line.removeAll()
                        while true {
                            if Date() > deadline {
                                throw MailboxError.network(L10n.string("The server took too long to answer."))
                            }
                            let next = try await readResponse(until: deadline, counting: &received)
                            switch next.kind {
                            case .continuation:
                                break
                            case .untagged:
                                if next.status == "BYE", !(arguments.first == .raw("LOGOUT")) {
                                    throw MailboxError.network(next.text.isEmpty ? L10n.string("The server closed the connection.") : next.text)
                                }
                                guard untagged.count < maxUntagged else {
                                    throw MailboxError.server(L10n.string("The server sent more data than expected."))
                                }
                                untagged.append(next)
                                continue
                            case .tagged:
                                throw MailboxError.server(next.text.isEmpty ? L10n.string("The server refused the request.") : next.text)
                            }
                            break
                        }
                    }
                    line.append(contentsOf: bytes)
                } else {
                    line.append(contentsOf: Array(IMAPArgument.quoted(value).utf8))
                }
            }
        }
        line.append(contentsOf: [13, 10])
        try await send(line)

        while true {
            if Date() > deadline {
                throw MailboxError.network(L10n.string("The server took too long to answer."))
            }
            let response = try await readResponse(until: deadline, counting: &received)
            switch response.kind {
            case .untagged:
                if response.status == "BYE", !(arguments.first == .raw("LOGOUT")) {
                    throw MailboxError.network(response.text.isEmpty ? L10n.string("The server closed the connection.") : response.text)
                }
                guard untagged.count < maxUntagged else {
                    throw MailboxError.server(L10n.string("The server sent more data than expected."))
                }
                untagged.append(response)
            case .continuation:
                continue
            case .tagged(let responseTag):
                guard responseTag == tag else { continue }
                if response.status == "OK" { return CommandResult(untagged: untagged, tagged: response) }
                if response.code.first?.uppercased() == "AUTHENTICATIONFAILED" || response.code.first?.uppercased() == "AUTHORIZATIONFAILED" {
                    throw MailboxError.server(response.text.isEmpty ? L10n.string("Sign-in failed.") : response.text)
                }
                if sensitive { throw MailboxError.server(response.text.isEmpty ? L10n.string("Sign-in failed.") : response.text) }
                throw MailboxError.server(response.text.isEmpty ? L10n.string("The server refused the request.") : response.text)
            }
        }
    }

    private func updateCapabilities(from response: IMAPResponse) {
        if response.code.first?.uppercased() == "CAPABILITY" {
            capabilities = Set(response.code.dropFirst().map { $0.uppercased() })
        }
    }

    // MARK: - Reading and writing

    /// The next whole response, by `deadline` however slowly it comes, with its size added to what the command has
    /// `received` (refused past `maxCommandBytes`): a server that sends a byte now and then, or answer after answer,
    /// held the search open, or filled the memory, without end. Either way the connection is dropped, so the goodbye
    /// that follows does not wait on that server again.
    private func readResponse(until deadline: Date, counting received: inout Int) async throws -> IMAPResponse {
        while true {
            if let length = try IMAPFraming.completeResponseLength(in: buffer, from: bufferOffset) {
                received += length
                guard received <= configuration.maxCommandBytes else {
                    cancel()
                    throw MailboxError.server(L10n.string("The server sent more data than expected."))
                }
                let bytes = Array(buffer[bufferOffset..<(bufferOffset + length)])
                bufferOffset += length
                if bufferOffset == buffer.count {
                    buffer.removeAll(keepingCapacity: true)
                    bufferOffset = 0
                } else if bufferOffset >= 64 * 1024 && bufferOffset * 2 >= buffer.count {
                    buffer.removeFirst(bufferOffset)
                    bufferOffset = 0
                }
                return try IMAPParser.parseResponse(bytes)
            }
            guard let connection else { throw MailboxError.network(L10n.string("Not connected.")) }
            try Task.checkCancellation()
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else {
                cancel()
                throw MailboxError.network(L10n.string("The server took too long to answer."))
            }
            let chunk: [UInt8]
            do {
                // Stopping a scan (or disconnecting) closes the connection at once instead of waiting out a read.
                chunk = try await withTaskCancellationHandler {
                    try await Self.receive(on: connection, timeout: min(configuration.commandTimeout, left))
                } onCancel: {
                    connection.cancel()
                }
            } catch {
                if Task.isCancelled { throw MailboxError.cancelled }
                if Date() >= deadline {
                    cancel()
                    throw MailboxError.network(L10n.string("The server took too long to answer."))
                }
                throw error
            }
            if chunk.isEmpty { throw MailboxError.network(L10n.string("The connection closed.")) }
            buffer.append(contentsOf: chunk)
            if buffer.count - bufferOffset > IMAPFraming.maxLiteral + 64 * 1024 {
                throw MailboxError.server(L10n.string("The server sent more data than expected."))
            }
        }
    }

    private func send(_ data: Data) async throws {
        guard let connection else { throw MailboxError.network(L10n.string("Not connected.")) }
        try Task.checkCancellation()
        let timeout = configuration.commandTimeout
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let once = ResumeOnce()
                    let timer = DispatchWorkItem {
                        if once.claim() {
                            connection.cancel()
                            continuation.resume(throwing: MailboxError.network(L10n.string("The mail server stopped responding.")))
                        }
                    }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                    connection.send(content: data, completion: .contentProcessed { error in
                        guard once.claim() else { return }
                        timer.cancel()
                        if let error { continuation.resume(throwing: Self.describe(error)) }
                        else { continuation.resume() }
                    })
                }
            } onCancel: {
                connection.cancel()
            }
        } catch {
            if Task.isCancelled { throw MailboxError.cancelled }
            throw error
        }
    }

    private static func waitUntilReady(_ connection: NWConnection, timeout: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = ResumeOnce()
            let timer = DispatchWorkItem {
                if once.claim() {
                    connection.cancel()
                    continuation.resume(throwing: MailboxError.network(L10n.string("Timed out connecting.")))
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.claim() { timer.cancel(); continuation.resume() }
                case .failed(let error):
                    if once.claim() { timer.cancel(); continuation.resume(throwing: Self.describe(error)) }
                case .waiting(let error):
                    // No such server, a port that turns the connection away, or no network: say so now
                    // instead of waiting out the timeout for a network change.
                    if once.claim() { timer.cancel(); connection.cancel(); continuation.resume(throwing: Self.describe(error)) }
                case .cancelled:
                    if once.claim() { timer.cancel(); continuation.resume(throwing: MailboxError.cancelled) }
                default:
                    break
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
            connection.start(queue: DispatchQueue(label: "pausely.imap.\(UUID().uuidString)"))
        }
    }

    private static func receive(on connection: NWConnection, timeout: TimeInterval) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { continuation in
            let once = ResumeOnce()
            let timer = DispatchWorkItem {
                if once.claim() {
                    connection.cancel()
                    continuation.resume(throwing: MailboxError.network(L10n.string("The mail server stopped responding.")))
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, isComplete, error in
                guard once.claim() else { return }
                timer.cancel()
                if let error { continuation.resume(throwing: describe(error)); return }
                if let data, !data.isEmpty { continuation.resume(returning: Array(data)); return }
                if isComplete { continuation.resume(returning: []); return }
                continuation.resume(returning: [])
            }
        }
    }

    /// What went wrong, in words a person can act on (never the system's error codes).
    private static func describe(_ error: NWError) -> MailboxError {
        switch error {
        case .tls:
            return .insecure(L10n.string("The mail server's security certificate couldn't be verified, so Pausely didn't connect."))
        case .dns:
            return .network(L10n.string("No server by that name was found. Check the server name."))
        case .posix(.ECONNREFUSED):
            return .network(L10n.string("The server turned the connection away. Check the server name and port."))
        case .posix(.ETIMEDOUT):
            return .network(L10n.string("The server took too long to answer."))
        case .posix(.ENETDOWN), .posix(.ENETUNREACH), .posix(.EHOSTUNREACH), .posix(.ENOTCONN):
            return .network(L10n.string("Check that your iPhone is online and try again."))
        default:
            return .network(L10n.string("Check your connection and try again."))
        }
    }

    private static func friendlyAuthMessage(_ detail: String) -> String {
        let lower = detail.lowercased()
        if lower.contains("application-specific") || lower.contains("app password") || lower.contains("web login required") {
            return L10n.string("This provider needs an app password, not your regular password.")
        }
        return L10n.string("The email or app password wasn't accepted. Check both and try again.")
    }

    /// "1:3,7,9:10" from UIDs.
    static func sequenceSet(_ uids: [UInt32]) -> String {
        let sorted = Array(Set(uids)).sorted()
        var parts: [String] = []
        var start = sorted.first ?? 0
        var previous = start
        for uid in sorted.dropFirst() {
            if uid == previous + 1 { previous = uid; continue }
            parts.append(start == previous ? "\(start)" : "\(start):\(previous)")
            start = uid
            previous = uid
        }
        if !sorted.isEmpty { parts.append(start == previous ? "\(start)" : "\(start):\(previous)") }
        return parts.joined(separator: ",")
    }
}

/// Makes sure a continuation is resumed exactly once when callbacks race a timer.
final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
