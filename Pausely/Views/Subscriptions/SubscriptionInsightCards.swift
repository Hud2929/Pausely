import SwiftUI

/// The day to cancel by, in one sentence. The screen's header already says when it renews, how many
/// days away that is and what it costs; this used to say all three again above the one thing that
/// is its own.
struct CancelTimingCard: View {
    let subscription: Subscription

    var body: some View {
        if let charge = RenewalDecisions.upcomingCharge(for: subscription, now: Date()),
           let timing = CancelTiming.line(for: charge, help: CancelHelp.find(for: subscription)) {
            VStack(alignment: .leading, spacing: 6) {
                Text("When to cancel")
                    .font(.headline)
                    .foregroundStyle(Color.inkText)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: timing.text)
                    .font(.body)
                    .foregroundStyle(timing.isUrgent ? Color.due : Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
