import SwiftUI

/// A row offering what Pro adds: its words, the Pro pill at the end of the title's first line, and a chevron. At the
/// accessibility sizes the pill sits under the words, as on the Tools rows: beside them it left the words a fifth of the
/// row. Under the title, at every size, it wrapped to a line of its own (seen in German, 2026-11-28).
struct ProOfferRow: View {
    let title: String
    var detail: String? = nil
    var titleFont: Font = .body.weight(.medium)
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pillUnder = typeSize.isAccessibilitySize
        Button {
            Feel.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: title)
                            .font(titleFont)
                            .foregroundStyle(Color.inkText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if let detail {
                            Text(verbatim: detail)
                                .font(.subheadline)
                                .foregroundStyle(Color.inkTextMuted)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if pillUnder { ProPill().padding(.top, 4) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !pillUnder { ProPill() }
                }
                RowChevron()
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Intro instructions and outcome slip for `ScreenshotImportView`.
struct ScreenshotImportReadyView: View {
    let canBatchImport: Bool
    var canScanScreenshot: Bool = true
    var onSeeBatchPro: (() -> Void)? = nil
    /// How many screenshots Pausely Pro reads at once.
    static let proBatch = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Import from screenshots")
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)

            if canScanScreenshot {
                Text("Pausely reads your screenshot on this iPhone. The image is never uploaded.")
                    .font(.body)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)

                // On ink between hairlines: paper is for money decided or proven, and these are instructions
                // (the rating of 2026-11-23).
                VStack(alignment: .leading, spacing: 0) {
                    Hairline()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("How it works")
                            .font(.headline)
                            .foregroundStyle(Color.inkText)
                            .accessibilityAddTraits(.isHeader)
                        stepLine(1, L10n.string("Open Apple Subscriptions, or your bank's transactions or statement."))
                        stepLine(2, canBatchImport
                                 ? L10n.string("Take one or more screenshots of the list.")
                                 : L10n.string("Take a screenshot of the list."))
                        stepLine(3, canBatchImport
                                 ? L10n.string("Pick them here and check what Pausely found before adding.")
                                 : L10n.string("Pick it here and check what Pausely found before adding."))
                    }
                    .padding(.vertical, 16)
                    Hairline()
                }
                .padding(.top, 24)

                if !canBatchImport {
                    if let onSeeBatchPro {
                        ProOfferRow(title: L10n.string("Unlimited screenshot imports (up to \(Self.proBatch) at once)"),
                                    detail: L10n.string("The free plan includes \(FreeTier.screenshotImportLimit) screenshot import."), action: onSeeBatchPro)
                            .accessibilityIdentifier("batchScreenshotProRow")
                            .padding(.top, 8)
                        Hairline()
                    } else {
                        Text("The free plan includes \(FreeTier.screenshotImportLimit) screenshot import.")
                            .font(.footnote)
                            .foregroundStyle(Color.inkTextFaint)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 16)
                    }
                }
            } else {
                Text("You've used your \(FreeTier.screenshotImportLimit) free screenshot import. Pausely Pro unlocks unlimited screenshot imports, up to \(Self.proBatch) at once.")
                    .font(.body)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                    .accessibilityIdentifier("screenshotFreeLimitMessage")

                VStack(alignment: .leading, spacing: 0) {
                    Hairline()
                    Text(FeatureFlags.inboxImportEnabled
                         ? L10n.string("You can still import from email or add subscriptions by hand for free.")
                         : L10n.string("You can still add subscriptions by hand for free."))
                        .font(.subheadline)
                        .foregroundStyle(Color.inkTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 16)
                    Hairline()
                }
                .padding(.top, 24)
            }
        }
    }

    private func stepLine(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // Digits of one width, so the three steps' words start in one column.
            Text(verbatim: L10n.number(number))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.inkText)
            Text(verbatim: text)
                .font(.subheadline)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ScreenshotImportOutcomeView: View {
    let result: TallyImporter.Outcome

    private var heading: String {
        if !result.added.isEmpty { return L10n.string("Added to your list") }
        if !result.pricesUpdated.isEmpty && !result.datesFilled.isEmpty { return L10n.string("Subscriptions updated") }
        if !result.pricesUpdated.isEmpty { return L10n.string("Prices updated") }
        if !result.datesFilled.isEmpty { return L10n.string("Renewal dates updated") }
        if !result.waiting.isEmpty { return L10n.string("Waiting for room") }
        return L10n.string("Already on your list")
    }

    var body: some View {
        let updatedNames = Set(result.datesFilled + result.pricesUpdated)
        let skippedAlreadyListed = result.alreadyListed.filter { !updatedNames.contains($0) }
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: heading)
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)

            // On ink: these are counts, not money, and paper is for money decided or proven (2026-11-23).
            VStack(alignment: .leading, spacing: 0) {
                Hairline()
                VStack(alignment: .leading, spacing: 10) {
                    if !result.added.isEmpty {
                        ProofLine(label: L10n.string("Added"), value: L10n.number(result.added.count), emphasised: true)
                        Text(verbatim: result.added.formatted(.list(type: .and).locale(L10n.locale)))
                            .font(.footnote)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !result.datesFilled.isEmpty {
                        if !result.added.isEmpty { Hairline() }
                        ProofLine(label: L10n.string("Renewal dates added"), value: L10n.number(result.datesFilled.count))
                    }
                    if !result.pricesUpdated.isEmpty {
                        if !result.added.isEmpty || !result.datesFilled.isEmpty { Hairline() }
                        ProofLine(label: L10n.string("Prices updated"), value: L10n.number(result.pricesUpdated.count))
                        Text(verbatim: result.pricesUpdated.formatted(.list(type: .and).locale(L10n.locale)))
                            .font(.footnote)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !result.waiting.isEmpty {
                        if !result.added.isEmpty || !result.datesFilled.isEmpty || !result.pricesUpdated.isEmpty { Hairline() }
                        ProofLine(label: L10n.string("Waiting for room"), value: L10n.number(result.waiting.count))
                        Text(L10n.string("Home shows the rest so you can choose which \(FreeTier.subscriptionLimit) to track or go Pro."))
                            .font(.footnote)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !skippedAlreadyListed.isEmpty {
                        if !result.added.isEmpty || !result.datesFilled.isEmpty || !result.pricesUpdated.isEmpty || !result.waiting.isEmpty { Hairline() }
                        ProofLine(label: L10n.string("Already on your list"), value: L10n.number(skippedAlreadyListed.count))
                        Text(verbatim: skippedAlreadyListed.formatted(.list(type: .and).locale(L10n.locale)))
                            .font(.footnote)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 14)
                .foregroundStyle(Color.inkText)
                Hairline()
            }
            .padding(.top, 20)
        }
    }
}

struct ScreenshotReadingView: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(count == 1 ? L10n.string("Reading your screenshot…")
                            : L10n.string("Reading \(count) screenshots…"))
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
                ProgressView().tint(Color.inkTextMuted)
                Text("Recognizing services, prices, and renewal dates on this iPhone.")
                    .font(.body)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // One element, the sentence with the spinner's "in progress": on its own the spinner was a
            // 20-point stop for VoiceOver, which the audit called too small to touch (2026-11-28).
            .accessibilityElement(children: .combine)
            .padding(.top, 8)
        }
    }
}

struct ScreenshotNothingFoundView: View {
    var note: String? = nil
    /// Every picked image failed: the page says it couldn't read them, not that it read them and found nothing.
    var unreadable: ScreenshotImportSupport.UnreadablePage? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: unreadable?.title ?? L10n.string("No subscriptions found in that image"))
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)

            Text(verbatim: unreadable?.body ?? note ?? L10n.string("Try a screenshot of Apple Settings › Subscriptions, or of a bank screen or statement that shows names and amounts. Zoom in first if the text is small."))
                .font(.body)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ScreenshotInactiveRow: View {
    let item: ScreenshotParser.DetectedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: item.name)
                .font(.body)
                .foregroundStyle(Color.inkTextMuted)
                .strikethrough(true, color: Color.inkTextFaint)
            if let amount = item.amount {
                Text(verbatim: item.frequency.pricedShort(MoneyFormat.string(amount, item.currency, locale: L10n.locale)))
                    .font(.footnote)
                    .foregroundStyle(Color.inkTextFaint)
                    .accessibilityLabel(Text(verbatim: item.frequency.priced(MoneyFormat.string(amount, item.currency, locale: L10n.locale))))
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
