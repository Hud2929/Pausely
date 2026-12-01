import Foundation
@testable import Pausely

/// Which stand-ins are in front of the mail services now, by class name.
private let standInNames = NSLock()
nonisolated(unsafe) private var currentStandIns: [String] = []

extension MailboxHTTP {
    /// Puts stand-ins for the mail services in front of every way out: the session mail is read through, and
    /// `URLSession.shared` (`URLProtocol.registerClass` reaches only that one). Without them a test's requests would go to
    /// the real servers. `[]` takes them away.
    static func useStandIns(_ classes: [AnyClass]) {
        standInNames.lock(); defer { standInNames.unlock() }
        for name in currentStandIns { NSClassFromString(name).map { URLProtocol.unregisterClass($0) } }
        classes.forEach { _ = URLProtocol.registerClass($0) }
        currentStandIns = classes.map(NSStringFromClass)
        let previous = session
        session = URLSession(configuration: configuration(standIns: classes))
        previous.finishTasksAndInvalidate()
    }
}
