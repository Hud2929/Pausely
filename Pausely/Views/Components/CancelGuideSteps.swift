import SwiftUI

/// Steps in order on the slip, each read by VoiceOver with its number.
struct NumberedSteps: View {
    let steps: [String]

    var body: some View {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: L10n.number(index + 1))
                    .font(.proof(.footnote, weight: .bold))
                Text(verbatim: step)
                    .font(.footnote)
                    .textSelection(.enabled)   // an address or a number can be copied
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// One service's cancel guide on the slip: the steps, what its page says beside them, and which page and day
/// they come from.
struct CancelGuideSteps: View {
    let guide: CancelGuide

    var body: some View {
        if guide.way == .none {
            // Said flatly only where its page says so.
            Text(guide.evidence == .page
                 ? L10n.string("\(guide.name) doesn't charge again, so there's nothing to cancel.")
                 : L10n.string("Pausely found no plan here that charges again. If you are being charged, ask its support."))
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            if let warning = guide.warning {
                Text(verbatim: warning)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.paperDue)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("erasesWarning")
            }
            Text("How to cancel").font(.footnote.weight(.semibold))
            NumberedSteps(steps: guide.steps.map(\.sentence))
            ForEach(guide.facts(readerRegion: Locale.current.region?.identifier), id: \.self) { fact in
                muted(fact)
            }
        }
        if let proof = guide.proof() { muted(proof) }
    }

    private func muted(_ words: String) -> some View {
        Text(verbatim: words)
            .font(.footnote)
            .foregroundStyle(Color.paperMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Where do you pay for Calm?": the service itself or a store. A store's subscriptions are cancelled in the
/// store, and the service's own page has no button for them.
struct PaidThroughQuestion: View {
    let name: String
    let stores: [String]
    /// Whether the service bills people itself as well. One sold only in its phone app does not.
    var offersItself = true
    /// The store chosen, or nil for the service itself.
    let answer: String?
    let choose: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.string("Where do you pay for \(name)?"))
                .font(.headline)
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            if offersItself { row(L10n.string("To \(name) itself"), store: nil) }
            ForEach(stores, id: \.self) { store in
                row(L10n.string("Through \(store)"), store: store)
            }
        }
    }

    private func row(_ title: String, store: String?) -> some View {
        ChoiceRow(title: title, isChosen: store == answer) { choose(store) }
            .accessibilityIdentifier("paidThrough_\(store ?? "service")")
    }
}
