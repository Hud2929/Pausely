import UserNotifications

/// When first-run setup asks iOS whether Pausely may send notifications: at the moment the person
/// chooses how early to be reminded before a charge, the one answer that means nothing without them.
/// Pure, so the moment is tested without the system prompt.
enum PermissionMoment {

    /// What the person did on the "How early should Pausely ask before a charge?" step.
    enum LeadAnswer: Equatable {
        /// Chose 7, 3 or 1 days before each charge.
        case lead(days: Int)
        /// Left the step with "Not now" (or went back): nothing was chosen.
        case notNow
    }

    /// True when arriving in the app right after first sign-up should immediately ask iOS for
    /// notification permission instead of leaving a passive button on Home.
    static func asksOnFirstSignUp(status: UNAuthorizationStatus, alreadyPrompted: Bool) -> Bool {
        !alreadyPrompted && status == .notDetermined
    }

    /// True when this answer is the moment to show the system prompt: a lead time was chosen and iOS
    /// has never asked. Allowed or refused earlier, the step behaves as it always has; iOS shows its
    /// prompt only once, and asking again would show nothing.
    static func asksForNotifications(after answer: LeadAnswer, status: UNAuthorizationStatus) -> Bool {
        guard case .lead(let days) = answer, [1, 3, 7].contains(days) else { return false }
        return status == .notDetermined
    }

    /// Whether the step says, under its question, that a prompt will follow: only when one will.
    static func captionSaysItWillAsk(status: UNAuthorizationStatus) -> Bool {
        status == .notDetermined
    }
}
