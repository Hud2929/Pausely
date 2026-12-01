import SwiftUI

/// After the setup questions, before anything is offered for sale: the two ways to bring in what is
/// not on the list yet, of equal weight, then a subscription by hand, then "Not now". Each way opens
/// its own screen and comes back here; what was added meanwhile is counted, and "Continue" then goes
/// on. Shown once (`ImportInvite`).
struct ImportInvitePage: View {
    /// What comes after is loading (the App Store's prices): no way in opens and "Continue" waits.
    var isWaiting = false
    let onContinue: () -> Void

    @ObservedObject private var store = SubscriptionStore.shared
    @State private var sheet: Sheet?
    /// The list as it was when the page opened, so what joins it is counted.
    @State private var startIDs: Set<UUID>?
    #if DEBUG
    /// `--demo-import-invite=added`: the page as it is after three were imported.
    var demoAlreadyAdded = 0
    #endif

    private enum Sheet: String, Identifiable {
        case screenshots, email, byHand
        var id: String { rawValue }
    }

    init(isWaiting: Bool = false, onContinue: @escaping () -> Void) {
        self.isWaiting = isWaiting
        self.onContinue = onContinue
    }

    #if DEBUG
    init(onContinue: @escaping () -> Void, demoAlreadyAdded: Int) {
        self.onContinue = onContinue
        self.demoAlreadyAdded = demoAlreadyAdded
    }
    #endif

    private var added: Int {
        guard let startIDs else { return 0 }
        return ImportInvite.added(before: startIDs, now: store.subscriptions.map(\.id))
    }

    var body: some View {
        ActionScreen {
            VStack(alignment: .leading, spacing: 0) {
                Text("Bring in the rest of your subscriptions")
                    .font(.question(.title))
                    .foregroundStyle(Color.inkText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 32)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("importInviteTitle")
                Text("Read them from screenshots or from your email instead of typing each one in.")
                    .font(.body)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                ImportChoices(onScreenshots: { sheet = .screenshots },
                              onEmail: FeatureFlags.inboxImportEnabled ? { sheet = .email } : nil)
                    .disabled(isWaiting)
                    .padding(.top, 20)
                if added > 0 {
                    Text(verbatim: L10n.string("\(added) added to your list"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                        .accessibilityIdentifier("importInviteAdded")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Layout.margin)
            .padding(.bottom, 16)
        } actions: {
            VStack(spacing: 10) {
                if added > 0 {
                    Button { onContinue() } label: { Text("Continue") }
                        .buttonStyle(.ink)
                        .accessibilityIdentifier("importInviteContinue")
                }
                Button { sheet = .byHand } label: { Text("Add one by hand") }
                    .buttonStyle(.ink(.quiet))
                    .accessibilityIdentifier("importInviteByHand")
                if added == 0 {
                    Button { onContinue() } label: {
                        Text("Not now")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextMuted)
                            .frame(maxWidth: .infinity)
                            .tapArea()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("importInviteNotNow")
                }
            }
            .disabled(isWaiting)
            .padding(.horizontal, Layout.margin)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .inkScreen()
        .preferredColorScheme(.dark)
        .onAppear {
            guard startIDs == nil else { return }
            #if DEBUG
            startIDs = Set(store.subscriptions.map(\.id).dropFirst(demoAlreadyAdded))
            #else
            startIDs = Set(store.subscriptions.map(\.id))
            #endif
        }
        // Each way in comes back here when it closes; "Done" in it closes it.
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .screenshots: ScreenshotImportView(onFinished: { self.sheet = nil })
            case .email: InboxImportView(onFinished: { self.sheet = nil })
            case .byHand: SubscriptionBrowserView()
            }
        }
    }
}
