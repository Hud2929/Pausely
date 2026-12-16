import SwiftUI

/// Subscriptions kept for when there's room on the free plan, with ways to swap or unlock all with Pro.
struct WaitingSection: View {
    let lines: [TallyLine]
    let totalCount: Int
    let currencyManager: CurrencyManager
    let onChoose: () -> Void
    let onSeePro: () -> Void
    /// Listed subscriptions the free plan holds since Pro ended (`FreePlanWatch`): still the person's, and
    /// each opens as any other does.
    var held: [Subscription] = []
    var onOpen: ((Subscription) -> Void)?

    private var sortedLines: [TallyLine] {
        lines.sorted { SubscriptionGroups.areInAlphabeticalOrder($0.name, $1.name, tieBreaker: $0.id, $1.id) }
    }

    private var sortedHeld: [Subscription] {
        held.sorted { SubscriptionGroups.areInAlphabeticalOrder($0.name, $1.name, tieBreaker: $0.id.uuidString, $1.id.uuidString) }
    }

    private var subtitle: String {
        let all = lines + held.map(TallyLine.init(heldOnFreePlan:))
        if let risk = PaywallCase.waitingRisk(lines: all, displayCurrency: currencyManager.selectedCurrency,
                                              proYearly: nil, proCurrency: nil, rates: currencyManager.rates) {
            let yearly = MoneyFormat.string(risk.yearlyAmount, risk.currency,
                                            locale: L10n.locale, wholeUnits: true)
            return L10n.string("About \(yearly) a year without reminders. The free plan tracks \(FreeTier.subscriptionLimit).")
        }
        return L10n.string("Kept for later: the free plan tracks \(FreeTier.subscriptionLimit). These aren't in your totals or reminders.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Waiting for room")
                    .font(.headline)
                    .foregroundStyle(Color.inkText)
                    // Wraps, never cut: "Waiting for ro…" at the largest text (2026-11-23).
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(sortedHeld) { sub in
                    // A held row opens its page (the lines below don't): the chevron says so, at full tap size.
                    Button { onOpen?(sub) } label: {
                        HStack(spacing: 10) {
                            LineOrStack(spacing: 8, lineSpacing: 2, spread: true, alignment: .firstTextBaseline) {
                                Text(verbatim: sub.name)
                                    .font(.body)
                                    .foregroundStyle(Color.inkTextMuted)
                                Text(verbatim: sub.billingFrequency.priced(MoneyFormat.string(sub.amount, sub.currency)))
                                    .font(.subheadline)
                                    .foregroundStyle(Color.inkTextFaint)
                            }
                            RowChevron()
                        }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: Layout.tapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("heldRow_\(sub.name)")
                    Hairline()
                }
                ForEach(sortedLines) { line in
                    LineOrStack(spacing: 8, lineSpacing: 2, spread: true, alignment: .firstTextBaseline) {
                        Text(verbatim: line.name)
                            .font(.body)
                            .foregroundStyle(Color.inkTextMuted)
                        Text(verbatim: (line.frequency ?? .monthly).priced(MoneyFormat.string(line.amount, line.currency)))
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextFaint)
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                    Hairline()
                }
            }
            LineOrStack(spacing: 16, lineSpacing: 4) {
                Button(action: onChoose) {
                    Text("Choose which to track")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkText)
                        .tapArea(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chooseWaitingButton")

                Button(action: onSeePro) {
                    Text("Track all \(totalCount) with Pro")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkTextMuted)
                        .underline()
                        .tapArea(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("waitingSeeProButton")
            }
        }
    }
}
