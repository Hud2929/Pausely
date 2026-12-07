import Foundation
import os.log

// MARK: - Structured Logger
/// Replaces ad-hoc `print()` statements with os.log for proper log levels,
/// persistence, and performance. Errors and faults are logged in release builds.
@MainActor
enum PauselyLogger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "app.pausely"

    private static func logger(for category: String) -> Logger {
        Logger(subsystem: subsystem, category: category)
    }

    static func info(_ message: String, category: String = "default") {
        logger(for: category).info("\(message)")
    }

    static func error(_ message: String, category: String = "default") {
        logger(for: category).error("\(message)")
    }

    #if DEBUG
    /// DEBUG: a measurement kept in the system log and readable there (`log show`), such as what the mail
    /// servers answered during a search. Only counts and the servers' own wording go through it: never
    /// mail, an address, a sender or a subject.
    static func diagnostic(_ message: String, category: String) {
        logger(for: category).notice("\(message, privacy: .public)")
    }
    #endif

}
