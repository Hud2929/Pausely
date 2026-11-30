import Foundation

/// "Bring in the rest of your subscriptions": the page after the setup questions that offers the two
/// imports, from screenshots and from email. Pure, so when it shows is tested.
enum ImportInvite {
    /// Set once the page has been shown on this iPhone: it is offered once.
    static let seenKey = "import_invite_seen"
    /// Set when screenshots were already read into the first run's slip: that person has imported.
    static let importedKey = "import_invite_imported"

    /// After the setup questions are answered, once, and not to someone who already brought
    /// subscriptions in (an inbox connected, or screenshots read during the first run).
    static func shows(questionsAnswered: Bool, alreadyShown: Bool, inboxesConnected: Int, importedDuringFirstRun: Bool) -> Bool {
        questionsAnswered && !alreadyShown && inboxesConnected == 0 && !importedDuringFirstRun
    }

    /// How many subscriptions joined the list while the page was open: those on it now that were not
    /// when it opened. One removed meanwhile does not lower the count of those added.
    static func added(before: Set<UUID>, now: [UUID]) -> Int {
        Set(now).subtracting(before).count
    }
}
