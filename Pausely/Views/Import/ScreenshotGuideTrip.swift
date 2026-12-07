import Foundation

/// The trip the screenshot guide sends a person on (2026-12-06): out to Apple's list of their subscriptions through
/// the link in step 1, a screenshot there, and back. Pure, so when the guide picks up by itself is tested.
///
/// Coming back counts only after the link was used and the app was away a moment (`minimumAway`): a glance at
/// Control Center, or a link that opened nothing, is not a trip. On the first return the guide's step 3 becomes its
/// main button and the photo picker opens by itself, once; after that it opens only when asked.
struct ScreenshotGuideTrip: Equatable {
    /// How long the app must be away for its return to count: shorter than taking a screenshot can be.
    static let minimumAway: TimeInterval = 3

    /// When the link to Apple's list was opened; nil until it was, or after it could not be opened.
    private(set) var linkOpenedAt: Date?
    /// When the app went to the background after that.
    private(set) var leftAt: Date?
    /// The person came back from the trip at least once: step 3 leads from then on.
    private(set) var hasReturned = false
    /// The picker has opened by itself on a return; it does not again.
    private(set) var pickerOpenedByItself = false

    /// The link was handed to the system.
    mutating func openedLink(at now: Date) {
        linkOpenedAt = now
    }

    /// The system could not open the link: no trip began, and the words under the button are the way.
    mutating func linkFailed() {
        linkOpenedAt = nil
        leftAt = nil
    }

    /// The app went to the background. Only a departure after the link counts.
    mutating func wentAway(at now: Date) {
        guard linkOpenedAt != nil, leftAt == nil else { return }
        leftAt = now
    }

    /// The app is active again. True when the picker should open by itself now: the first return from a trip.
    mutating func cameBack(at now: Date) -> Bool {
        guard let left = leftAt else { return false }
        leftAt = nil
        guard now.timeIntervalSince(left) >= Self.minimumAway else { return false }
        hasReturned = true
        guard !pickerOpenedByItself else { return false }
        pickerOpenedByItself = true
        return true
    }

    /// Step 3 ("Come back and choose it") is the main button: after the first return.
    var stepThreeLeads: Bool { hasReturned }
}

/// How this device takes a screenshot (Apple support 102616): with Face ID, or any device without a Home button, the
/// side button (an iPad's top button) and volume up together; with a Home button, the side or top button and Home.
enum ScreenshotKeys: Equatable {
    case sideAndVolumeUp, topAndVolumeUp, sideAndHome, topAndHome

    /// A device without a Home button shows the home indicator, so its window has a bottom safe-area inset.
    static func on(hasHomeButton: Bool, isPad: Bool) -> ScreenshotKeys {
        switch (hasHomeButton, isPad) {
        case (false, false): .sideAndVolumeUp
        case (false, true): .topAndVolumeUp
        case (true, false): .sideAndHome
        case (true, true): .topAndHome
        }
    }

    var instruction: String {
        switch self {
        case .sideAndVolumeUp: L10n.string("Press the side button and the volume up button at the same time.")
        case .topAndVolumeUp: L10n.string("Press the top button and the volume up button at the same time.")
        case .sideAndHome: L10n.string("Press the side button and the Home button at the same time.")
        case .topAndHome: L10n.string("Press the top button and the Home button at the same time.")
        }
    }

    var usesHomeButton: Bool { self == .sideAndHome || self == .topAndHome }
}
