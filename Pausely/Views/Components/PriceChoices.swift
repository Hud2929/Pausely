import SwiftUI

/// The plans a service's own page lists, under an amount field. Tapping one fills the form with its
/// price, and a yearly plan sets the billing cycle to yearly. An approximate price says so on its row.
/// Under them, one quiet line: where the figures were read and the day.
///
/// A single plan read for the person's country is not offered as a row: the form fills it in, as
/// it always has, and only the line saying where it comes from is shown.
struct PriceChoices: View {
    let suggestion: PriceSuggestion
    /// The plan the form now holds, which is ticked.
    let chosen: PlanChoice?
    /// False while the form says it itself ("This is a typical price. Type over it…"): said twice, it
    /// read as two instructions.
    var saysHowToChoose = true
    let onPick: (PlanChoice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if suggestion.offersChoices, saysHowToChoose {
                Text(suggestion.kind == .about
                     ? L10n.string("These prices are approximate. Tap one, or type what you pay.")
                     : L10n.string("Tap your plan, or type what you pay."))
                    .font(.footnote)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if suggestion.offersChoices {
                VStack(spacing: 0) {
                    ForEach(Array(suggestion.choices.enumerated()), id: \.element.id) { index, choice in
                        if index > 0 { Hairline() }
                        row(choice, index: index)
                    }
                }
            }
            Text(verbatim: PriceAdvice.sourceLine(for: suggestion))
                .font(.footnote)
                .foregroundStyle(Color.inkTextFaint)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("priceSourceLine")
        }
    }

    private func row(_ choice: PlanChoice, index: Int) -> some View {
        let isChosen = choice == chosen
        return Button {
            Feel.selection()
            onPick(choice)
        } label: {
            SideBySide {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .opacity(isChosen ? 1 : 0)
                        .accessibilityHidden(true)
                    Text(verbatim: choice.plan)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } trailing: {
                Text(verbatim: PriceAdvice.priceText(choice))
                    .font(.proof(.subheadline))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.inkText)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: Layout.tapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
        .accessibilityIdentifier("planChoice_\(index)")
    }
}
