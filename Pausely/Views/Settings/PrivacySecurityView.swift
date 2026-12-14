import SwiftUI

/// Where a person's data lives, the two documents that govern it, and the way to delete all of it.
/// Every statement here describes what the build does; a row for a feature that is switched off is not shown.
struct PrivacySecurityView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var authManager = AuthManager.shared
    @ObservedObject private var appLock = AppLock.shared
    @AppStorage(SpotlightManager.hiddenKey) private var spotlightHidden = false
    @State private var showingDeleteAccountConfirmation = false
    @State private var showingEraseLocalConfirmation = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var showingPrivacyPolicy = false
    @State private var showingTermsOfService = false

    var body: some View {
        SettingsPage(title: "Privacy & security") {
            SettingsSection {
                lockRow
                spotlightRow
            }

            SettingsSection(title: "Your data") {
                SettingsRow(title: L10n.string("Your subscription list"),
                            detail: authManager.isGuest
                                ? L10n.string("Kept only on this iPhone under iOS data protection until you choose to create an account.")
                                : L10n.string("Synced to Pausely's servers over an encrypted connection and encrypted at rest. Other accounts can't read it."))
                SettingsRow(title: L10n.string("History, receipt and Pause Plan"),
                            detail: L10n.string("Protected on this iPhone by iOS data protection, and synced to your account when you sign in so reinstalling never loses them."))
                SettingsRow(title: L10n.string("Import from screenshots"),
                            detail: L10n.string("Screenshots are read on this iPhone using on-device text recognition and are never saved or sent anywhere."))
                SettingsRow(title: L10n.string("Cancellation difficulty ratings"),
                            detail: authManager.isGuest
                                ? L10n.string("Available once you sign in. In local-only mode, nothing is sent to Pausely's servers.")
                                : L10n.string("Optional 1–5 ratings you submit after cancelling are combined into anonymous averages per service."))
                if FeatureFlags.inboxImportEnabled {
                    SettingsRow(title: L10n.string("Import from email"),
                                detail: L10n.string("Receipts are read on this iPhone. A few facts of each charge are kept (who charged, how much, when, how often), never the email itself."))
                }
                SettingsRow(title: L10n.string("No ads, no selling data"),
                            detail: L10n.string("Pausely has no ad or tracking SDKs and never sells your data."))
            }

            SettingsSection(title: "Terms and privacy") {
                Button { showingPrivacyPolicy = true } label: {
                    SettingsRow(title: L10n.string("Privacy Policy")) { RowChevron() }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("privacyPolicyRow")
                Button { showingTermsOfService = true } label: {
                    SettingsRow(title: L10n.string("Terms of Service")) { RowChevron() }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("termsRow")
            }

            SettingsSection(title: authManager.isGuest ? "This iPhone" : "Your account") {
                if authManager.isGuest {
                    Button { showingEraseLocalConfirmation = true } label: {
                        SettingsRow(title: L10n.string("Erase local data"),
                                    detail: L10n.string("Remove your list, history, and Pause Plan from this iPhone"), titleColor: .due)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("eraseLocalDataButton")
                    .alert("Erase local data?", isPresented: $showingEraseLocalConfirmation) {
                        Button("Cancel", role: .cancel) {}
                        Button("Erase", role: .destructive) {
                            Task {
                                await authManager.eraseLocalGuestData()
                                Feel.landed()
                                dismiss()
                            }
                        }
                    } message: {
                        Text("This removes your subscription list, Savings Receipt history, and Pause Plan from this iPhone. It does not cancel any subscriptions.")
                    }
                } else {
                    Button { showingDeleteAccountConfirmation = true } label: {
                        SettingsRow(title: L10n.string("Delete account"),
                                    detail: L10n.string("Permanently remove your account and all its data"), titleColor: .due) {
                            if isDeleting { ProgressView().tint(Color.inkText) }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeleting)
                    .accessibilityIdentifier("deleteAccountButton")
                    .alert("Delete account?", isPresented: $showingDeleteAccountConfirmation) {
                        Button("Cancel", role: .cancel) {}
                        Button("Delete", role: .destructive) { Task { await deleteAccount() } }
                    } message: {
                        Text(deleteWarning)
                    }
                    .alert("Couldn't delete your account", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(deleteError ?? "")
                    }
                }
            }
        }
        // The policies have one copy, on the website. It opens here, without leaving the app.
        .sheet(isPresented: $showingPrivacyPolicy) { LegalPage.privacy.view }
        .sheet(isPresented: $showingTermsOfService) { LegalPage.terms.view }
    }

    /// The lock on opening Pausely. Off unless turned on; turning it on asks the iPhone first. On an iPhone
    /// with no passcode there is nothing to lock with, and the row says how to get one.
    private var lockRow: some View {
        let kind = appLock.kind
        let detail = kind.map {
            L10n.string("Asks for \($0.name) when you open Pausely, or come back after 30 seconds away. Widgets, reminders, Spotlight and Shortcuts are not locked.")
        } ?? L10n.string("Set a passcode for this iPhone in Settings to lock Pausely.")
        return SettingsRow(title: L10n.string("Lock Pausely"), detail: detail) {
            Toggle(isOn: Binding(get: { appLock.isEnabled },
                                 set: { on in Task { await appLock.setEnabled(on) } })) { EmptyView() }
                .labelsHidden().tint(Color.inkTextMuted)
                .disabled(kind == nil && !appLock.isEnabled)
                .accessibilityIdentifier("appLockToggle")
        }
        .accessibilityElement(children: .combine)
    }

    /// Whether iPhone search shows the list. On unless turned off; off takes every subscription out of
    /// search at once and keeps it out (`SpotlightManager.isShown`).
    private var spotlightRow: some View {
        SettingsRow(title: L10n.string("Show in Spotlight"),
                    detail: L10n.string("Spotlight finds each subscription by name and shows its price. When this is off, none of them appear in search.")) {
            Toggle(isOn: Binding(get: { !spotlightHidden },
                                 set: { SpotlightManager.shared.setShown($0, subscriptions: SubscriptionStore.shared.subscriptions) })) { EmptyView() }
                .labelsHidden().tint(Color.inkTextMuted)
                .accessibilityIdentifier("spotlightToggle")
        }
        .accessibilityElement(children: .combine)
    }

    /// What deleting does and does not do. An account that signs in with Apple is told Apple's sheet
    /// comes next, so it isn't a surprise.
    private var deleteWarning: String {
        let warning = L10n.string("This permanently deletes your account, your subscription list and your history from Pausely's servers and this iPhone. It doesn't cancel any subscriptions, including Pausely Pro. To cancel those, open Settings, tap your name, then Subscriptions.")
        guard AuthManager.shared.signsInWithApple else { return warning }
        return warning + "\n\n" + L10n.string("Apple will ask you to confirm first.")
    }

    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await AuthManager.shared.deleteAccount()
            Feel.landed()
            dismiss()
        } catch is CancellationError {
            // The person closed Apple's sheet: nothing was deleted and there is nothing to report.
        } catch {
            // The address is one the person may have to type: in the system's narrow alert it is
            // not hyphenated either.
            deleteError = AddressText.inSentence(L10n.string("Check your connection and try again. If it keeps failing, email \(AppConfig.supportEmail) and we'll delete it within 30 days."))
        }
    }

}
