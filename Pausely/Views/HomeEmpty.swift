import SwiftUI

/// Home, and the Subscriptions tab, when nothing is on the list yet: the two imports lead, as they do
/// after the setup questions, then one by hand.
struct HomeEmpty: View {
    let onAdd: () -> Void
    var onImportScreenshots: (() -> Void)? = nil
    /// Nil while finding subscriptions in email is switched off (`FeatureFlags`).
    var onImportEmail: (() -> Void)?
    /// Which screen it is on, for the buttons' identifiers: "home" keeps Home's own; the Subscriptions tab,
    /// whose header + is already "addSubscriptionButton", gives its own.
    var screen = "home"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nothing on your list yet.")
                .font(.question(.title2))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
            Text("Add what you pay for. Pausely asks before each renewal whether it's still worth it.")
                .font(.body)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let onImportScreenshots {
                ImportChoices(onScreenshots: onImportScreenshots, onEmail: onImportEmail,
                              screenshotsID: "\(screen)ImportScreenshotsButton", emailID: "\(screen)ImportEmailButton")
                    .quickTourTarget(.screenshotImport, active: screen == "home")
                    .padding(.top, 12)
            }
            Button(action: onAdd) { Text("Add one by hand") }
                .buttonStyle(.ink(.quiet))
                .accessibilityIdentifier(screen == "home" ? "addSubscriptionButton" : "\(screen)AddByHandButton")
                .padding(.top, 12)
        }
    }
}
