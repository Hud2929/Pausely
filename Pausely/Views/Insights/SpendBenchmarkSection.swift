import SwiftUI

/// Insights' "Compared with others": where the person's monthly total falls among anonymous totals
/// from people who keep their list in a Pausely account. Plain sentences in the screen's own text
/// colours, with no colour, mark or badge that calls a figure good or bad. The comparison is made
/// here, on the iPhone (`SpendComparison`); nothing about the person is sent for it. The section is
/// not there at all when there is no benchmark to compare with or nothing on the list is charging.
struct SpendBenchmarkSection: View {
    @ObservedObject private var service = SpendBenchmarkService.shared
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared

    private var comparison: SpendComparison? {
        guard FeatureFlags.spendBenchmarkEnabled else { return nil }
        return SpendComparison.make(benchmark: service.benchmark, subscriptions: store.subscriptions,
                                    currency: currencyManager.selectedCurrency, rates: currencyManager.rates)
    }

    var body: some View {
        if let comparison {
            VStack(alignment: .leading, spacing: 0) {
                Text("Compared with others")
                    .font(.headline)
                    .foregroundStyle(Color.inkText)
                    .padding(.top, 32)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: comparison.standing.sentence)
                        .font(.body)
                        .foregroundStyle(Color.inkText)
                    if let typical = comparison.typical {
                        Text(verbatim: typical)
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextMuted)
                    }
                    Text(verbatim: comparison.footnote)
                        .font(.footnote)
                        .foregroundStyle(Color.inkTextMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("spendBenchmark")
            }
        }
    }
}
