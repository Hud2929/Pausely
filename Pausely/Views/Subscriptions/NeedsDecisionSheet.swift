import SwiftUI

/// Dedicated list of every subscription currently waiting for a keep-or-cancel decision,
/// so tapping any "Needs a decision" message jumps straight to the exact items without hunting.
struct NeedsDecisionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared
    @ObservedObject private var eventLog = LifecycleEventLog.shared
    @ObservedObject private var pausePlanStore = PausePlanStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var selectedDecision: DecisionTarget?
    @State private var sortOrder: SubscriptionGroups.SortOrder = .alphabetical

    private struct DecisionTarget: Identifiable {
        let id: UUID
    }

    private struct DecisionItem: Identifiable {
        let pending: RenewalDecisions.Pending
        let subscription: Subscription
        var id: UUID { subscription.id }
    }

    private var items: [DecisionItem] {
        // Touch eventLog so deciding Keep/Cancel/Decide later updates this list immediately.
        _ = eventLog.events.count
        let pending = VerdictCenter.shared.pendingDecisions(rotating: pausePlanStore.activePlan)
        let byId = Dictionary(uniqueKeysWithValues: store.subscriptions.map { ($0.id, $0) })
        let matched = pending.compactMap { item -> DecisionItem? in
            guard let sub = byId[item.subscriptionId] else { return nil }
            return DecisionItem(pending: item, subscription: sub)
        }
        let currency = currencyManager.selectedCurrency
        let rates = currencyManager.rates
        return matched.sorted { lhs, rhs in
            if sortOrder == .highestTotal {
                let leftCost = lhs.subscription.monthlyCost(in: currency, rates: rates) ?? -1
                let rightCost = rhs.subscription.monthlyCost(in: currency, rates: rates) ?? -1
                if leftCost != rightCost { return leftCost > rightCost }
            }
            return SubscriptionGroups.areInAlphabeticalOrder(lhs.subscription.name, rhs.subscription.name,
                                                             tieBreaker: lhs.subscription.id.uuidString,
                                                             rhs.subscription.id.uuidString)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        ScreenTitle(text: L10n.string("Upcoming payments"))
                        Text("Payments coming up soon. Tap any to see its details or cancel before you're charged.")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if items.count > 1 {
                            HStack(spacing: 8) {
                                sortPill(L10n.string("A–Z"), selected: sortOrder == .alphabetical, id: "decisionSortAZ") {
                                    sortOrder = .alphabetical
                                }
                                sortPill(L10n.string("By total"), selected: sortOrder == .highestTotal, id: "decisionSortTotal") {
                                    sortOrder = .highestTotal
                                }
                                Spacer()
                            }
                            .padding(.top, 8)
                        }
                    }

                    if items.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color.gold)
                                .accessibilityHidden(true)
                            Text("All caught up.")
                                .font(.headline)
                                .foregroundStyle(Color.inkText)
                            Text("No upcoming payments right now.")
                                .font(.subheadline)
                                .foregroundStyle(Color.inkTextMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 12)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { Hairline() }
                                decisionRow(item)
                            }
                        }
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .readableScroll()
            .inkScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.gold)
                        .accessibilityIdentifier("needsDecisionDoneButton")
                }
            }
            .sheet(item: $selectedDecision, onDismiss: {
                ReviewPromptManager.shared.askAfterDecisionMade()
            }) { target in
                RenewalVerdictView(subscriptionId: target.id)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func decisionRow(_ item: DecisionItem) -> some View {
        let days = Calendar.billing.calendarDays(from: Date(), to: item.pending.date)
        let relative = L10n.relativeDay(days)
        let when = item.pending.isTrialEnd
            ? L10n.string("Trial ends \(relative)")
            : L10n.string("Renews \(relative)")
        let detail = when + " · " + item.subscription.chargeText

        return Button {
            Feel.selection()
            selectedDecision = DecisionTarget(id: item.subscription.id)
        } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        rowText(item.subscription.name, detail: detail, urgent: days <= 1)
                        decidePill
                    }
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        ServiceLogoView(name: item.subscription.name, category: item.subscription.category, size: 40)
                        rowText(item.subscription.name, detail: detail, urgent: days <= 1)
                        Spacer(minLength: 8)
                        decidePill
                    }
                }
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("needsDecisionRow_\(item.subscription.name)")
    }

    private func rowText(_ name: String, detail: String, urgent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.inkText)
                .multilineTextAlignment(.leading)
            Facts(detail)
                .font(.subheadline)
                .foregroundStyle(urgent ? Color.due : Color.inkTextMuted)
                .multilineTextAlignment(.leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var decidePill: some View {
        Text("View")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.inkText)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(Color.oliveShadow.opacity(0.6), in: Capsule())
            .overlay(Capsule().stroke(Color.gold.opacity(0.65), lineWidth: 1))
    }

    private func sortPill(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            Feel.selection()
            withAnimation(Motion.unlessReduced(Motion.touch)) { action() }
        } label: {
            Text(verbatim: title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.ink : Color.inkTextMuted)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(selected ? Color.gold : Color.inkRaised, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.clear : Color.oliveShadow, lineWidth: 1))
                .tapArea(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(id)
    }
}
