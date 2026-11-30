import SwiftUI

/// The one quiet line under the review's likely slip that says how many other charges were read, and shows or hides them
/// in place (2026-11-29). A shop's purchase or a bill is never a subscription the person asked for: they open the section
/// when they want to add one. VoiceOver reads the count and whether the section is open.
struct OtherChargesToggle: View {
    let count: Int
    @Binding var isOpen: Bool

    var body: some View {
        Button {
            Feel.selection()
            withAnimation(Motion.unlessReduced(Motion.touch)) { isOpen.toggle() }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: L10n.string("\(count) other charges read"))
                    .font(.subheadline)
                    .foregroundStyle(Color.inkTextMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    Text(isOpen ? "Hide" : "Show")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkText)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.inkText)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
            }
            .frame(maxWidth: .infinity, minHeight: Layout.tapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: L10n.string("\(count) other charges read")))
        .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
        .accessibilityHint(isOpen ? Text("Hides the charges that do not look like subscriptions")
                                  : Text("Shows the charges that do not look like subscriptions"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("otherChargesToggle")
    }
}
