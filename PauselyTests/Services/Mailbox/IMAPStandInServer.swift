import Foundation
@preconcurrency import Network
@testable import Pausely

/// A mail server on this Mac, inside the test, that answers each command as the test says: what a slow or hostile
/// server does, without one. Plain TCP on 127.0.0.1, which only a debug build's client accepts
/// (`IMAPClient.Configuration.allowsInsecureLocalhost`). Its greeting names its capabilities, so the client asks
/// for nothing before it signs in.
final class IMAPStandInServer: @unchecked Sendable {
    enum Answer {
        /// These lines, in order (each gets its CRLF), the tagged reply among them.
        case lines([String])
        /// The start of an answer, then a byte every quarter second until the client goes.
        case trickle(String)
        /// No answer at all.
        case silence
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "pausely.tests.imap-stand-in")
    private let lock = NSLock()
    private var open: [NWConnection] = []
    private var received: [String] = []
    private let answer: (_ tag: String, _ command: String) -> Answer
    private(set) var port: UInt16 = 0

    /// Every command the client sent, without its tag ("LOGIN …", "LIST \"\" \"*\"", "LOGOUT").
    var commands: [String] { lock.lock(); defer { lock.unlock() }; return received }

    init(answer: @escaping (_ tag: String, _ command: String) -> Answer) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        self.answer = answer
    }

    /// Listening, with its port known.
    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = ResumeOnce()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.port = self?.listener.port?.rawValue ?? 0
                    if once.claim() { continuation.resume() }
                case .failed(let error):
                    if once.claim() { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
        lock.lock(); let connections = open; open = []; lock.unlock()
        connections.forEach { $0.cancel() }
    }

    private func accept(_ connection: NWConnection) {
        lock.lock(); open.append(connection); lock.unlock()
        connection.start(queue: queue)
        send("* OK [CAPABILITY IMAP4rev1 AUTH=PLAIN] stand-in ready\r\n", on: connection)
        read(connection, pending: Data())
    }

    private func read(_ connection: NWConnection, pending: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var pending = pending
            if let data { pending.append(data) }
            while let end = pending.range(of: Data("\r\n".utf8)) {
                let line = String(decoding: pending[pending.startIndex..<end.lowerBound], as: UTF8.self)
                pending.removeSubrange(pending.startIndex..<end.upperBound)
                self.handle(line, on: connection)
            }
            if error == nil, !isComplete { self.read(connection, pending: pending) }
        }
    }

    private func handle(_ line: String, on connection: NWConnection) {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        lock.lock(); received.append(parts[1]); lock.unlock()
        switch answer(parts[0], parts[1]) {
        case .lines(let lines): send(lines.map { $0 + "\r\n" }.joined(), on: connection)
        case .trickle(let start): send(start, on: connection); drip(on: connection)
        case .silence: break
        }
    }

    private func drip(on connection: NWConnection) {
        queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard case .ready = connection.state else { return }
            connection.send(content: Data("a".utf8), completion: .contentProcessed { error in
                if error == nil { self?.drip(on: connection) }
            })
        }
    }

    private func send(_ text: String, on connection: NWConnection) {
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in })
    }
}
