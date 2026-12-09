import SwiftUI

/// Screenshot import where a list is shown (Home, the Subscriptions tab, the + page). The owner, 2026-12-08:
/// "make the screenshot even more prominent". Until the person has added something from a screenshot, it is a
/// raised card with a gold edge, its mark in gold and one line on what to do; after that it steps back to the
/// one-line row (`ImportChoices`, compact): they know where it is, and a card would only push their money down.
struct ScreenshotImportOffer: View {
    let id: String
    let action: () -> Void

    @AppStorage(ScreenshotImportOffer.usedKey) private var used = false

    /// Set once subscriptions have been added from a screenshot on this iPhone.
    static let usedKey = "screenshot_import_used"

    /// Something was added from a screenshot: the offer steps back to one line. An import that added nothing
    /// (all already listed, or nothing chosen) leaves the card where it is.
    static func recordUse(added: Int, _ defaults: UserDefaults = .standard) {
        guard added > 0 else { return }
        defaults.set(true, forKey: usedKey)
    }

    var body: some View {
        if used {
            ImportChoices(onScreenshots: action, onEmail: nil, screenshotsID: id, compact: true)
        } else {
            ScreenshotImportCard(id: id, action: action)
        }
    }
}

/// The card itself: the whole of it is the button, at least a thumb high at every text size.
struct ScreenshotImportCard: View {
    let id: String
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 44

    var body: some View {
        Button {
            Feel.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                MarkedWords(alignment: .center, spacing: 14) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.gold)
                        .frame(width: markSize, height: markSize)
                        .background(Color.ink, in: Circle())
                        .overlay { Circle().stroke(Color.oliveShadow, lineWidth: 1) }
                        .accessibilityHidden(true)
                } words: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: L10n.string("Import from screenshots"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.inkText)
                        Text(verbatim: L10n.string("Take a screenshot of Apple's Subscriptions page. You check what is found before anything is added."))
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                RowChevron()
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: Layout.tapTarget, alignment: .leading)
            .background(Color.inkRaised, in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                    .stroke(Color.gold, lineWidth: 1.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id)
    }
}
