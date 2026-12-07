import SwiftUI

/// One row of the screenshot review: its tick, its name and price, the facts under it, and a pencil at its trailing edge
/// that opens the row's editor (name, price, how often and day). The tick and the price behave as they always did: a tap
/// on the row ticks it (or asks for the price it lacks) and a tap on the price opens the editor at the price.
struct ScreenshotReviewRow: View {
    let item: ScreenshotParser.DetectedItem
    /// The subscription already on the list under the row's name; nil when the rows go to the first-run slip.
    let existing: Subscription?
    let keptForLater: Bool
    let inOtherCharges: Bool
    let isOn: Bool
    let rates: CurrencyRates
    let onToggle: () -> Void
    /// Opens the editor: `ScreenshotRowEditing` says on what, and how it was asked for.
    let onEdit: (ScreenshotRowEditing) -> Void

    /// From the name's first baseline up to the middle of its first line, where the row's tick is centred.
    @ScaledMetric(relativeTo: .body) private var nameLineMiddle: CGFloat = 6

    var body: some View {
        // A period Pausely only assumed is the listed subscription's own, on the row as in every decision.
        let shown = ScreenshotImportSupport.decided(item, against: existing)
        let fillsDate = existing.map { ScreenshotImportSupport.canFillDate(existing: $0, item: item) } ?? false
        let updatesPrice = existing.map { ScreenshotImportSupport.canUpdatePrice(existing: $0, item: item) } ?? false
        let selectable = existing == nil || fillsDate || updatesPrice
        let ticked = selectable && isOn
        let showsPeriod = ScreenshotImportSupport.showsPeriod(item, otherCharge: inOtherCharges, ticked: ticked)
        let tap = {
            guard selectable else { return }
            if item.amount == nil { onEdit(ScreenshotRowEditing(item: shown, focusesAmount: true, ticksOnSave: true)) } else { onToggle() }
        }

        // The tick is centred on the name's first line, however the line wraps.
        MarkedWords(alignment: .nameLineMiddle, spacing: 12) {
            Image(systemName: selectable ? (ticked ? "checkmark.circle.fill" : "circle") : "checkmark.circle")
                .font(.title3)
                .foregroundStyle(ticked ? Color.paperInk : Color.paperMuted)
                .tapArea(.leading)
                .alignmentGuide(.nameLineMiddle) { $0[VerticalAlignment.center] }
                .accessibilityHidden(true)
        } words: {
            VStack(alignment: .leading, spacing: 4) {
                LineOrStack(spacing: 8, lineSpacing: 4, spread: true, besideShare: 0.45) {
                    Text(verbatim: item.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(selectable ? Color.paperInk : Color.paperMuted)
                        .multilineTextAlignment(.leading)
                        .alignmentGuide(.nameLineMiddle) { $0[.firstTextBaseline] - nameLineMiddle }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    price(shown, showsPeriod: showsPeriod)
                }
                if let detail = ScreenshotImportSupport.detailLine(for: item, existing: existing, fillsDate: fillsDate,
                                                                   updatesPrice: updatesPrice, keptForLater: keptForLater,
                                                                   otherCharge: inOtherCharges, ticked: ticked) {
                    let isHike = updatesPrice && existing.map {
                        ScreenshotImportSupport.isPriceIncrease(existing: $0, item: item, rates: rates)
                    } == true
                    Facts(detail)
                        .font(.footnote)
                        .foregroundStyle(isHike ? Color.paperDue : Color.paperMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Room at the trailing edge for the pencil, which is an element of its own for VoiceOver.
        .padding(.trailing, Layout.tapTarget)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: ScreenshotImportSupport.rowSummary(
            item, existing: existing, fillsDate: fillsDate, updatesPrice: updatesPrice, keptForLater: keptForLater,
            otherCharge: inOtherCharges, ticked: ticked)))
        .accessibilityAddTraits(selectable ? (ticked ? [.isButton, .isSelected] : .isButton) : [])
        .accessibilityAction { tap() }
        .accessibilityAction(named: item.amount != nil ? Text("Edit price") : Text("Add price")) {
            onEdit(ScreenshotRowEditing(item: shown, focusesAmount: true, ticksOnSave: item.amount == nil))
        }
        .accessibilityIdentifier("screenshotRow_\(item.name)")
        .overlay(alignment: .topTrailing) {
            Button {
                Feel.selection()
                onEdit(ScreenshotRowEditing(item: shown))
            } label: {
                Image(systemName: "pencil")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.paperMuted)
                    .tapArea()
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .accessibilityLabel(L10n.string("Correct \(item.name)"))
            .accessibilityHint(L10n.string("Name, amount, billing cycle and date"))
            .accessibilityIdentifier("screenshotRowEdit_\(item.name)")
        }
    }

    /// The price, a button that opens the editor at the price: with its period, alone (an unticked other charge nobody
    /// read a period for), or "Add price" when none was read.
    private func price(_ shown: ScreenshotParser.DetectedItem, showsPeriod: Bool) -> some View {
        Button {
            Feel.selection()
            onEdit(ScreenshotRowEditing(item: shown, focusesAmount: true, ticksOnSave: item.amount == nil))
        } label: {
            Group {
                if let amount = item.amount, showsPeriod {
                    PricePerPeriod(
                        amount: MoneyFormat.string(amount, item.currency, locale: L10n.locale),
                        frequency: shown.frequency,
                        amountFont: .subheadline.weight(.bold).monospacedDigit(),
                        periodFont: .footnote.weight(.medium),
                        periodColor: .paperMuted
                    )
                    .foregroundStyle(Color.paperInk)
                    .underline(true, color: Color.paperInk.opacity(0.35))
                } else if let amount = item.amount {
                    Text(verbatim: MoneyFormat.string(amount, item.currency, locale: L10n.locale))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.paperInk)
                        .underline(true, color: Color.paperInk.opacity(0.35))
                } else {
                    Text("Add price")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.paperDue)
                        .underline()
                }
            }
            .tapArea(.trailing)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.amount != nil
                            ? L10n.string("Edit price for \(item.name)")
                            : L10n.string("Add price for \(item.name)"))
    }
}

extension VerticalAlignment {
    /// The middle of a row's first line of words.
    enum NameLineMiddle: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }
    static let nameLineMiddle = VerticalAlignment(NameLineMiddle.self)
}
