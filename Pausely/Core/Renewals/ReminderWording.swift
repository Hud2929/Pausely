import Foundation

/// The words of a renewal reminder: the amount and the day, then a closing that fits what the person
/// said they want Pausely to catch first in setup (`OnboardingProfile.Goal`). Trial reminders and
/// Pause Plan handoffs keep their own words. Pure, so each goal's wording is tested.
enum ReminderWording {

    /// How a renewal reminder ends.
    enum Closing: Equatable {
        /// "Keep it or cancel it?": the free-trials goal, and no goal chosen.
        case keepOrCancel
        /// "Do you still use it?": the goal of cutting subscriptions no longer used.
        case stillUseIt
        /// "Is it this month's pick?": the rotation goal, for a service Pause Plan can rotate.
        case thisMonthsPick
        /// The charge said as a whole year's: the annual-bills goal, for a yearly plan.
        case wholeYear
    }

    /// The closing for one subscription. A goal that does not fit it (a rotation question about a
    /// storage plan, a whole year about a monthly one) leaves the wording as it was.
    static func closing(goal: OnboardingProfile.Goal?, frequency: BillingFrequency, rotates: Bool) -> Closing {
        switch goal {
        case .cutUnused: return .stillUseIt
        case .rotateStreaming: return rotates ? .thisMonthsPick : .keepOrCancel
        case .watchAnnualAndHikes: return frequency == .yearly ? .wholeYear : .keepOrCancel
        case .catchTrials, nil: return .keepOrCancel
        }
    }

    /// The body of a renewal reminder (`amount` formatted in the subscription's own currency, `day`
    /// as every screen writes it). Nil for a reminder that is not about a renewal.
    static func renewalBody(_ kind: ReminderPlanner.Kind, amount: String, day: String, closing: Closing) -> String? {
        switch kind {
        case .renewalHeadsUp:
            switch closing {
            case .keepOrCancel: return L10n.string("\(amount) on \(day). Keep it or cancel it?")
            case .stillUseIt: return L10n.string("\(amount) on \(day). Do you still use it?")
            case .thisMonthsPick: return L10n.string("\(amount) on \(day). Is it this month's pick?")
            case .wholeYear: return L10n.string("\(amount) for a whole year, on \(day). Keep it or cancel it?")
            }
        case .renewalTomorrow:
            switch closing {
            case .keepOrCancel: return L10n.string("\(amount) tomorrow. Cancel today if you don't want it to renew.")
            case .stillUseIt: return L10n.string("\(amount) tomorrow. Do you still use it? If not, cancel today.")
            case .thisMonthsPick: return L10n.string("\(amount) tomorrow. Is it this month's pick? If not, cancel today.")
            case .wholeYear: return L10n.string("\(amount) for a whole year, tomorrow. Cancel today if you don't want it to renew.")
            }
        case .renewalToday:
            switch closing {
            case .keepOrCancel: return L10n.string("\(amount) is due today.")
            case .stillUseIt: return L10n.string("\(amount) is due today. Do you still use it?")
            case .thisMonthsPick: return L10n.string("\(amount) is due today. Is it this month's pick?")
            case .wholeYear: return L10n.string("\(amount) for a whole year is due today.")
            }
        default:
            return nil
        }
    }
}
