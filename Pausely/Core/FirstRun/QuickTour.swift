import CoreGraphics
import Foundation

/// The quick tour: a live five-step walkthrough over the app's four tabs, shown once to someone new when
/// they first reach Home, and any time from Profile. Each step switches to its real tab, scrolls to its
/// real control, spotlights it in gold and explains what it does in a sentence or two.
///
/// "New" means this iPhone took them through the first run (the guess, the tally and the reveal), however they
/// left it: with an account, signing in, or trying without one. Someone updating from an earlier version never
/// went through it here, so the tour does not interrupt them (What's New points them to it instead).
enum QuickTour {
    /// Set when the first run ends; cleared once the tour has been shown.
    static let pendingKey = "quick_tour_pending"

    /// The real on-screen control each walkthrough step spotlights.
    enum Target: String, Hashable, CaseIterable, Sendable {
        case homeTotal
        case screenshotImport
        case subscriptionsList
        case insightsOverview
        case profileSettings
    }

    /// Where the callout card sits relative to the spotlighted element.
    enum CalloutPlacement: Equatable, Sendable {
        case below
        case above
        case centered
    }

    struct Page: Identifiable, Equatable {
        let id: Int
        /// An SF Symbol, drawn in gold beside the step label.
        let symbol: String
        /// The tab index in `MainTabView` (`0` Home, `1` Subscriptions, `2` Insights, `3` Profile).
        let tab: Int
        /// The control on that tab to scroll into view and spotlight.
        let target: Target
        let tabTitle: String
        let title: String
        let body: String
    }

    /// Each step pairs a real place in the app with a title of a few words and one or two short sentences,
    /// in the names the app shows (Home, Subscriptions, Insights, Profile, the Savings Receipt).
    static var pages: [Page] {
        [
            Page(id: 0, symbol: "house", tab: 0, target: .homeTotal,
                 tabTitle: L10n.string("Home"),
                 title: L10n.string("See it all on Home"),
                 body: L10n.string("What you pay each month, and what charges next.")),
            Page(id: 1, symbol: "photo.on.rectangle.angled", tab: 0, target: .screenshotImport,
                 tabTitle: L10n.string("Home"),
                 title: L10n.string("Add with a screenshot"),
                 body: L10n.string("Screenshot Apple's Subscriptions page and choose it here. Or tap + and pick a service.")),
            Page(id: 2, symbol: "bell", tab: 1, target: .subscriptionsList,
                 tabTitle: L10n.string("Subscriptions"),
                 title: L10n.string("A reminder before each charge"),
                 body: L10n.string("Before something renews, you get a reminder. Keep it or cancel it.")),
            Page(id: 3, symbol: "chart.bar", tab: 2, target: .insightsOverview,
                 tabTitle: L10n.string("Insights"),
                 title: L10n.string("See where it goes"),
                 body: L10n.string("Insights shows where your money goes. What you cancel is counted on your Savings Receipt.")),
            Page(id: 4, symbol: "person", tab: 3, target: .profileSettings,
                 tabTitle: L10n.string("Profile"),
                 title: L10n.string("Make it yours"),
                 body: L10n.string("In Profile, choose your currency, language, reminders and light or dark look.")),
        ]
    }

    /// The first run has ended on this iPhone: the tour waits for the first arrival on Home.
    static func arm(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pendingKey)
    }

    /// The tour has been shown (finished, skipped or dismissed): it does not come back by itself.
    static func markShown(_ defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: pendingKey)
    }

    /// Whether Home opens the tour now. Never over a UI test or a demo launch, which drive the screens
    /// themselves (`--demo-quick-tour` opens it on its own), and never over another sheet: it then waits
    /// for the next launch.
    static func presents(pending: Bool, automated: Bool, anotherSheetIsUp: Bool) -> Bool {
        pending && !automated && !anotherSheetIsUp
    }

    // MARK: - Spotlight geometry

    /// Expands a measured control rect by `inset` on every side so the gold frame breathes around it,
    /// then clamps the result inside the safe area bounds so it never collides with the status bar or edges.
    static func paddedSpotlight(_ rect: CGRect, inset: CGFloat = 10, clampedTo bounds: CGRect) -> CGRect {
        guard rect.width > 4, rect.height > 4, bounds.width > 16, bounds.height > 16 else { return .zero }
        let expanded = rect.insetBy(dx: -inset, dy: -inset)
        let safe = bounds.insetBy(dx: 8, dy: 4)
        let clamped = expanded.intersection(safe)
        guard !clamped.isNull, clamped.width > 8, clamped.height > 8 else { return .zero }
        return clamped
    }

    /// Chooses whether the callout card docks below the spotlight, above it, or centred as a scrollable card.
    /// Accessibility text sizes always use `.centered` so large type never clips or fights a spotlight for room.
    static func placement(for spotlight: CGRect?, in safeBounds: CGRect, cardHeight: CGFloat = 240, largeText: Bool) -> CalloutPlacement {
        guard !largeText, let spotlight, !spotlight.isEmpty else { return .centered }
        let gap: CGFloat = 16
        let spaceBelow = safeBounds.maxY - spotlight.maxY - gap
        let spaceAbove = spotlight.minY - safeBounds.minY - gap
        if spaceBelow >= cardHeight { return .below }
        if spaceAbove >= cardHeight { return .above }
        if max(spaceBelow, spaceAbove) < 160 { return .centered }
        return spaceBelow >= spaceAbove ? .below : .above
    }

    /// Horizontal offset of the callout caret relative to `cardRect.minX`, aimed at `targetCenterX` while
    /// keeping clear of the card's rounded corners.
    static func caretOffsetX(targetCenterX: CGFloat, cardRect: CGRect, minInset: CGFloat = 28) -> CGFloat {
        let clampedMin = min(minInset, cardRect.width / 2)
        let clampedMax = max(clampedMin, cardRect.width - clampedMin)
        return min(max(targetCenterX - cardRect.minX, clampedMin), clampedMax)
    }
}
