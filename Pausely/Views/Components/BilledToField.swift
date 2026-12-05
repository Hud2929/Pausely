import SwiftUI

/// Reusable "Billed to" input with 1-tap chips for saved & recently used payment cards.
struct BilledToField: View {
    @Binding var paymentMethod: String
    var identifier: String? = nil
    var onPickChip: (() -> Void)? = nil

    @ObservedObject private var methodStore = PaymentMethodStore.shared
    @ObservedObject private var subscriptionStore = SubscriptionStore.shared

    private var chips: [String] {
        methodStore.suggestions(for: subscriptionStore.subscriptions)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Billed to")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.inkTextMuted)
                .accessibilityHidden(true)

            if let identifier {
                InkTextField(placeholder: "", text: $paymentMethod, autocapitalization: .words)
                    .accessibilityLabel("Billed to")
                    .accessibilityIdentifier(identifier)
            } else {
                InkTextField(placeholder: "", text: $paymentMethod, autocapitalization: .words)
                    .accessibilityLabel("Billed to")
            }

            Text("For example: Apple, Visa ending in 4242, or PayPal.")
                .font(.footnote)
                .foregroundStyle(Color.inkTextFaint)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chips, id: \.self) { label in
                        chip(label)
                    }
                }
            }
        }
    }

    private func chip(_ label: String) -> some View {
        let selected = paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(label) == .orderedSame
        return Button {
            Feel.selection()
            onPickChip?()
            paymentMethod = selected ? "" : label
        } label: {
            Text(verbatim: label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? Color.ink : Color.inkTextMuted)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? Color.gold : Color.inkRaised, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.gold : Color.oliveShadow, lineWidth: 1))
                .tapArea(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
