import SwiftUI

/// Which inbox to connect: a row for each kind this build offers. A provider with its own sign-in is
/// opened from here; an inbox reached with an app password is handed to the screen, which opens the
/// form for it.
struct InboxProviderList: View {
    /// Called as a row is chosen, before its sign-in opens: a sheet showing this list closes on it.
    let onChoose: () -> Void
    /// An inbox reached with an app password: its preset, or nil for any other server.
    let onAppPassword: (IMAPPreset?) -> Void
    /// Optional deferred OAuth handler so a sheet can finish dismissing before `ASWebAuthenticationSession` presents.
    var onOAuth: ((MailboxKind) -> Void)? = nil

    @ObservedObject private var scanner = InboxScanner.shared
    /// The provider whose sign-in is being opened: its row shows that it was heard until the web
    /// sheet arrives (nothing changed for a second or two, and a second tap started a second sign-in).
    @State private var connectingID: String?

    /// Gmail by app password is listed only where "Sign in with Google" isn't: two Gmail rows side by side
    /// asked people to choose between ways in they couldn't tell apart (A14, 2026-11-22). A gmail.com
    /// address typed under "Other email" still finds it (`IMAPPreset.forAddress`).
    private var googleSignIn: Bool { FeatureFlags.gmailImportEnabled && GmailMailboxProvider.isConfigured }

    private var microsoftSignIn: Bool { MicrosoftMail.signInAvailable }

    /// One row of the list: a provider's own sign-in, an inbox reached with an app password, or any other.
    enum Row: Hashable {
        case googleSignIn, microsoftSignIn, appPassword(String), other
    }

    /// The rows in the order a person looks for their inbox: Gmail, then Outlook and Hotmail, then iCloud,
    /// Yahoo and AOL, then any other. Without Google's sign-in (every release build until Google approves
    /// it) Gmail is reached by app password; there is never a second Gmail row beside it (A14, 2026-11-22).
    nonisolated static func rows(googleSignIn: Bool, microsoftSignIn: Bool, appPasswords: Bool) -> [Row] {
        var rows: [Row] = []
        if googleSignIn { rows.append(.googleSignIn) } else if appPasswords { rows.append(.appPassword("gmail-imap")) }
        if microsoftSignIn { rows.append(.microsoftSignIn) }
        if appPasswords { rows += ["icloud", "yahoo", "aol"].map(Row.appPassword) + [.other] }
        return rows
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.rows(googleSignIn: googleSignIn, microsoftSignIn: microsoftSignIn,
                              appPasswords: FeatureFlags.imapImportEnabled), id: \.self) { item in
                switch item {
                case .googleSignIn:
                    row(Text(verbatim: "Gmail"), detail: Text("Sign in with Google"), icon: "Gmail", id: "connectGmail") {
                        signIn(.gmail, "connectGmail") { await scanner.connectGmail() }
                    }
                case .microsoftSignIn:
                    // Said before the sign-in, where it decides whether to try: an organization's account
                    // may be stopped on Microsoft's page.
                    row(Text(verbatim: "Outlook, Hotmail, Live, MSN"),
                        detail: Text("Sign in with Microsoft. A work or school account may need its organization's approval."),
                        icon: "Outlook", id: "connectMicrosoft") {
                        signIn(.microsoft, "connectMicrosoft") { await scanner.connectMicrosoft() }
                    }
                case .appPassword(let id):
                    if let preset = IMAPPreset.find(id) {
                        row(Text(verbatim: preset.name), detail: Text("With an app password"), icon: preset.name, id: "connect-\(id)") {
                            onAppPassword(preset)
                        }
                    }
                case .other:
                    row(Text("Other email"), detail: Text("GMX, WEB.DE, Zoho, Fastmail and more"), icon: "", id: "connect-other") {
                        onAppPassword(nil)
                    }
                }
            }
        }
    }

    /// A provider's own sign-in: handed to the screen where a sheet must close first, opened here otherwise.
    private func signIn(_ kind: MailboxKind, _ id: String, _ action: @escaping () async -> Void) {
        if let onOAuth {
            onOAuth(kind)
        } else {
            onChoose()
            connect(id, action)
        }
    }

    /// Opens a provider's sign-in once: while it is on its way, its row shows a spinner and no
    /// row takes another tap.
    private func connect(_ id: String, _ signIn: @escaping () async -> Void) {
        guard connectingID == nil else { return }
        connectingID = id
        Task {
            await signIn()
            connectingID = nil
        }
    }

    private func row(_ title: Text, detail: Text, icon: String, id: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    // The mark is above its words at the accessibility text sizes, like every
                    // other mark: beside them it left "Other email" a column one word wide, and
                    // the envelope, drawn at the text's size in a box 36 points wide, ran out of
                    // the row and into the words (seen 2026-11-17).
                    MarkedWords(alignment: .center, spacing: 12) {
                        ProviderMark(name: icon, size: 36)
                    } words: {
                        VStack(alignment: .leading, spacing: 2) {
                            title
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color.inkText)
                                .multilineTextAlignment(.leading)
                            detail
                                .font(.subheadline)
                                .foregroundStyle(Color.inkTextMuted)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 8)
                    if connectingID == id {
                        ProgressView().tint(Color.inkTextMuted)
                    } else {
                        RowChevron()
                    }
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(connectingID != nil)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(id)
            Hairline()
        }
    }
}

/// "Add an inbox", over the page that already has one: the same list, in a sheet of its own.
struct ProviderSheet: View {
    let onChoose: () -> Void
    let onAppPassword: (IMAPPreset?) -> Void
    var onOAuth: ((MailboxKind) -> Void)? = nil
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                InboxProviderList(onChoose: onChoose, onAppPassword: onAppPassword, onOAuth: onOAuth).padding(Layout.margin)
            }
            .readableScroll()
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle("Add an inbox")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel", action: onCancel).foregroundStyle(Color.inkText)
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// A provider's mark, drawn by the app: the first letter of its name on a quiet tile, or the envelope for
/// any other inbox. No logo is fetched: opening "Import from email" asks nothing of any mail provider's
/// site before the person picks one, and the tile is the same offline, online and on a first launch
/// (`InboxPrivacyTests.testChoosingAnInboxAsksNothingOfAnyMailSite`).
struct ProviderMark: View {
    /// The provider's name; empty for any other inbox, which gets the envelope.
    let name: String
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        ZStack {
            shape.fill(Color.inkLifted)
            if let letter = name.first {
                Text(verbatim: String(letter).uppercased())
                    .font(.total(size * 0.44, weight: .semibold))
                    .foregroundStyle(Color.inkText)
            } else {
                Image(systemName: "envelope")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.46)
                    .foregroundStyle(Color.inkTextMuted)
            }
        }
        .frame(width: size, height: size)
        .overlay(shape.stroke(Color.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}
