import Foundation

/// The quick tour: five short pages on how Pausely works, shown once to someone new when they first reach
/// Home, and any time from Profile. The owner, 2026-12-08: "make a little quick tutorial on the app for all new
/// users explaining everything briefly and which is very easy to read".
///
/// "New" means this iPhone took them through the first run (the guess, the tally and the reveal), however they
/// left it: with an account, signing in, or trying without one. Someone updating from an earlier version never
/// went through it here, so the tour does not interrupt them (What's New points them to it instead).
enum QuickTour {
    /// Set when the first run ends; cleared once the tour has been shown.
    static let pendingKey = "quick_tour_pending"

    struct Page: Identifiable, Equatable {
        let id: Int
        /// An SF Symbol, drawn in gold over the title.
        let symbol: String
        let title: String
        let body: String
    }

    /// Each page is a title of a few words and one or two short sentences, in the names the app shows
    /// (Home, Insights, Profile, the Savings Receipt), so what the tour says is what the person then sees.
    static var pages: [Page] {
        [
            Page(id: 0, symbol: "house",
                 title: L10n.string("See it all on Home"),
                 body: L10n.string("What you pay each month, and what charges next.")),
            Page(id: 1, symbol: "photo.on.rectangle.angled",
                 title: L10n.string("Add with a screenshot"),
                 body: L10n.string("Screenshot Apple's Subscriptions page and choose it here. Or tap + and pick a service.")),
            Page(id: 2, symbol: "bell",
                 title: L10n.string("A reminder before each charge"),
                 body: L10n.string("Before something renews, you get a reminder. Keep it or cancel it.")),
            Page(id: 3, symbol: "chart.bar",
                 title: L10n.string("See where it goes"),
                 body: L10n.string("Insights shows where your money goes. What you cancel is counted on your Savings Receipt.")),
            Page(id: 4, symbol: "person",
                 title: L10n.string("Make it yours"),
                 body: L10n.string("In Profile, choose your currency, language, reminders and light or dark look.")),
        ]
    }

    /// The first run has ended on this iPhone: the tour waits for the first arrival on Home.
    static func arm(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pendingKey)
    }

    /// The tour has been shown (finished, skipped or swiped away): it does not come back by itself.
    static func markShown(_ defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: pendingKey)
    }

    /// Whether Home opens the tour now. Never over a UI test or a demo launch, which drive the screens
    /// themselves (`--demo-quick-tour` opens it on its own), and never over another sheet: it then waits
    /// for the next launch.
    static func presents(pending: Bool, automated: Bool, anotherSheetIsUp: Bool) -> Bool {
        pending && !automated && !anotherSheetIsUp
    }
}
