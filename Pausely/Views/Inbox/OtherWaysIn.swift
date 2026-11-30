import SwiftUI

/// The ways in that need no inbox, offered where an inbox can't be connected: importing from
/// screenshots, and adding by hand. Each opens over the page it is on and comes back to it.
struct OtherWaysIn: View {
    /// Starts each button's identifier: "\(prefix)ScreenshotsButton", "\(prefix)ByHandButton".
    let prefix: String

    private enum Way: String, Identifiable {
        case screenshots, byHand
        var id: String { rawValue }
    }
    @State private var way: Way?

    var body: some View {
        VStack(spacing: 10) {
            Button { way = .screenshots } label: { Text("Import from screenshots") }
                .buttonStyle(.ink(.quiet))
                .accessibilityIdentifier("\(prefix)ScreenshotsButton")
            Button { way = .byHand } label: { Text("Add one by hand") }
                .buttonStyle(.ink(.quiet))
                .accessibilityIdentifier("\(prefix)ByHandButton")
        }
        .sheet(item: $way) { way in
            switch way {
            case .screenshots: ScreenshotImportView()
            case .byHand: SubscriptionBrowserView()
            }
        }
    }
}

/// A sign-in that didn't connect, said where the inboxes are chosen. Where Microsoft gave no access (a
/// work or school account its organization hasn't let Pausely read, or access declined on its page),
/// the message says so and the other ways in follow it: there is nothing to retry until someone else acts.
struct InboxSignInProblem: View {
    let message: String
    var identifier = "inboxProblem"
    /// The other ways' identifiers: one on the page of inboxes, another on a page over it (`OtherWaysIn`).
    var waysPrefix = "notApproved"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProblemLine(message: message, identifier: identifier)
            if Self.offersOtherWays(message) {
                OtherWaysIn(prefix: waysPrefix)
            }
        }
    }

    nonisolated static func offersOtherWays(_ message: String) -> Bool {
        message == MailboxError.notApproved.errorDescription
    }
}
