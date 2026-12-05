import SwiftUI

/// A ranked row on Insights: a name, an amount, and a bar showing its size against the largest.
struct BarRow: View {
    let title: String
    let value: String
    let share: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SideBySide(spacing: 12) {
                Text(verbatim: title)
                    .font(.body)
                    .foregroundStyle(Color.inkText)
            } trailing: {
                Text(verbatim: value)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(Color.inkText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.track).frame(height: 3)
                    Capsule().fill(Color.gold).frame(width: max(3, geo.size.width * share), height: 3)
                }
            }
            .frame(height: 3)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

/// Lists the subscriptions inside one overlap cluster so the person can inspect/cancel any item
/// OR mark individual items as "Not overlapping" so they leave the group immediately.
struct OverlapDetailSheet: View {
    let cluster: OverlapDetector.Cluster
    let onSelect: (UUID) -> Void
    var onRotateWithPausePlan: (() -> Void)? = nil
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared
    @ObservedObject private var dismissals = OverlapDismissalStore.shared
    @Environment(\.dismiss) private var dismiss

    private var group: OverlapDetector.Group? {
        OverlapDetector.groups(in: store.subscriptions,
                               currency: currencyManager.selectedCurrency,
                               rates: currencyManager.rates,
                               excluded: dismissals.dismissedKeys)
            .first { $0.cluster == cluster }
    }

    private var canRotate: Bool {
        guard let group else { return false }
        return group.subscriptions.filter { $0.billingFrequency == .monthly && !$0.isPausely }.count >= 2
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: cluster.title)
                        .font(.question(.title))
                        .foregroundStyle(Color.inkText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)

                    if let group {
                        Text(L10n.string("Together these cost \(MoneyFormat.total(group.annualTotal, currencyManager.selectedCurrency, converted: group.isConverted, locale: L10n.locale)) a year. Tap any service to review or cancel it, or mark an item as not overlapping."))
                            .font(.body)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                            .padding(.bottom, group.unconvertibleCount > 0 ? 6 : 20)

                        if group.unconvertibleCount > 0 {
                            Text(group.unconvertibleCount == 1
                                 ? L10n.string("1 subscription is in a currency without an exchange rate and isn't in this total.")
                                 : L10n.string("\(group.unconvertibleCount) subscriptions are in currencies without an exchange rate and aren't in this total."))
                                .font(.footnote)
                                .foregroundStyle(Color.inkTextMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.bottom, 20)
                        }

                        ForEach(Array(group.subscriptions.enumerated()), id: \.element.id) { index, sub in
                            if index > 0 { Hairline() }
                            overlapItemRow(sub)
                        }

                        if canRotate, let onRotateWithPausePlan {
                            Button {
                                Feel.selection()
                                onRotateWithPausePlan()
                                dismiss()
                            } label: {
                                Text("Rotate with Pause Plan")
                            }
                            .buttonStyle(.ink(.quiet))
                            .padding(.top, 24)
                            .accessibilityIdentifier("overlapRotatePausePlanButton")
                        }
                    } else {
                        Text("No overlapping services left in this group.")
                            .font(.body)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 12)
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
                        .accessibilityIdentifier("overlapDoneButton")
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: group == nil) { _, empty in
            if empty { dismiss() }
        }
    }

    private func overlapItemRow(_ sub: Subscription) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Feel.selection()
                onSelect(sub.id)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    ServiceLogoView(name: sub.name, category: sub.category, size: 36)
                    LineOrStack(spacing: 8, lineSpacing: 2, spread: true, besideShare: 0.45) {
                        Text(verbatim: sub.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.inkText)
                            .multilineTextAlignment(.leading)
                        Text(verbatim: sub.billingFrequency.priced(sub.chargeText))
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Color.inkTextMuted)
                    }
                    RowChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            Button {
                Feel.selection()
                withAnimation(Motion.unlessReduced(Motion.touch)) {
                    dismissals.exclude(subscriptionId: sub.id, from: cluster)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "minus.circle")
                        .font(.caption.weight(.semibold))
                    Text("Not overlapping")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Color.inkTextMuted)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Color.inkRaised, in: Capsule())
                .overlay(Capsule().stroke(Color.oliveShadow, lineWidth: 1))
                .tapArea(.leading)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dismissOverlap_\(sub.name)")
        }
        .padding(.vertical, 12)
    }
}
