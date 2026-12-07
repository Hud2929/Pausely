import SwiftUI

/// The two ways to bring subscriptions in, as two rows of equal weight: from screenshots, and from
/// email. Drawn as the subscription screen draws its tools (a mark, the name, one line under it, a
/// chevron), between hairlines, so neither is the screen's main button and neither outranks the
/// other. Used where the list is filled: after the setup questions, Home with nothing on it, and the
/// catalog behind the + button. Once there is a list, screenshot import stays in reach on its own, one line
/// high (`compact`): on Home and the Subscriptions tab, and first on the + page (the owner, 2026-12-07:
/// "make screenshot import more prominent"; it was offered only on an empty list, behind +, and in Profile).
struct ImportChoices: View {
    /// Nil where the page offers screenshots in a place of its own (the catalog's, above its search).
    let onScreenshots: (() -> Void)?
    /// Nil where email import is not in the build (`FeatureFlags`).
    let onEmail: (() -> Void)?
    let screenshotsID: String
    let emailID: String
    /// The name alone, on one line, the line under it said by VoiceOver: an offer that stays quiet over a page
    /// with its own business, pushing the money on Home down by one short row.
    let compact: Bool

    init(onScreenshots: (() -> Void)?, onEmail: (() -> Void)?,
         screenshotsID: String = "importChoiceScreenshots", emailID: String = "importChoiceEmail", compact: Bool = false) {
        self.onScreenshots = onScreenshots
        self.onEmail = onEmail
        self.screenshotsID = screenshotsID
        self.emailID = emailID
        self.compact = compact
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The marks' column; it widens with the text, as the marks do.
    @ScaledMetric(relativeTo: .body) private var markColumn: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            if let onScreenshots {
                choice(icon: "photo.on.rectangle.angled", title: L10n.string("Import from screenshots"),
                       detail: L10n.string("Read on this iPhone. You check what was found before anything is added."),
                       id: screenshotsID, action: onScreenshots)
            }
            if let onEmail {
                if onScreenshots != nil { Hairline() }
                choice(icon: "envelope", title: L10n.string("Import from email"),
                       detail: L10n.string("Read on this iPhone, read-only. You check what was found before anything is added."),
                       id: emailID, action: onEmail)
            }
            Hairline()
        }
    }

    private func choice(icon: String, title: String, detail: String, id: String, action: @escaping () -> Void) -> some View {
        Button {
            Feel.selection()
            action()
        } label: {
            HStack(spacing: 14) {
                let markWidth: CGFloat? = MarkPlacement.sitsAbove(largeText: typeSize.isAccessibilitySize) ? nil : markColumn
                MarkedWords(alignment: .center, spacing: 14) {
                    Image(systemName: icon)
                        .font(.body)
                        .foregroundStyle(Color.inkText)
                        .frame(width: markWidth)
                        .accessibilityHidden(true)
                } words: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.inkText)
                            .multilineTextAlignment(.leading)
                        if !compact {
                            Text(verbatim: detail)
                                .font(.subheadline)
                                .foregroundStyle(Color.inkTextMuted)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Spacer(minLength: 8)
                RowChevron()
            }
            .padding(.vertical, compact ? 10 : 14)
            .tapArea(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: compact ? detail : ""))
        .accessibilityIdentifier(id)
    }
}
