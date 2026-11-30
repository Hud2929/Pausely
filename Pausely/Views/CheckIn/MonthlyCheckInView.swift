import SwiftUI

/// The monthly check-in: last month on one paper slip. The total in serif, everything else printed
/// in mono, and one way on: the first renewal of this month still waiting for a decision.
struct MonthlyCheckInView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var eventLog = LifecycleEventLog.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared
    @State private var reviewing: Subscription?

    var body: some View {
        let report = CheckInCenter.lastMonth()
        ActionScreen {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    LeaveButton("Close") { dismiss() }
                        .accessibilityIdentifier("checkInCloseButton")
                    Spacer()
                }
                if let report {
                    Text(verbatim: L10n.string("\(CheckInWords.month(report.month)) check-in"))
                        .font(.headline)
                        .foregroundStyle(Color.inkText)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    slip(report).padding(.top, 16)
                } else {
                    Text("Nothing was charged last month, so there is no check-in for it.")
                        .font(.body)
                        .foregroundStyle(Color.inkTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.bottom, 16)
        } actions: {
            actions(report)
                .padding(.horizontal, Layout.margin)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
        .inkScreen()
        .preferredColorScheme(.dark)
        .onAppear { if let report { CheckInCenter.markOpened(report.month) } }
        .sheet(item: $reviewing) { sub in RenewalVerdictView(subscriptionId: sub.id) }
    }

    @ViewBuilder private func actions(_ report: MonthlyCheckIn.Report?) -> some View {
        if let report, let next = report.firstAwaiting,
           let sub = store.subscriptions.first(where: { $0.id == next.subscriptionId }) {
            VStack(spacing: 10) {
                Button { reviewing = sub } label: {
                    Text(verbatim: L10n.string("Review what renews in \(CheckInWords.month(report.nextMonth))"))
                }
                .buttonStyle(.ink)
                .accessibilityIdentifier("checkInReviewButton")
            }
        } else {
            Button { dismiss() } label: { Text("Done") }
                .buttonStyle(.ink)
                .accessibilityIdentifier("checkInDoneButton")
        }
    }

    private func slip(_ report: MonthlyCheckIn.Report) -> some View {
        PaperSlip(tornTop: true, tornBottom: true) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: L10n.string("Paid in \(CheckInWords.month(report.month))"))
                        .font(.proof(.footnote))
                        .foregroundStyle(Color.paperMuted)
                    // Drawn smaller before it is cut; two lines at the accessibility sizes, as on Home.
                    Text(verbatim: CheckInWords.money(report.paid))
                        .font(.question(.largeTitle, weight: .semibold))
                        .lineLimit(DashboardView.totalLines(largeText: typeSize.isAccessibilitySize))
                        .minimumScaleFactor(0.5)
                    proof(L10n.string("\(report.charges.count) charges"))
                    if let change = CheckInWords.changeLine(report) { proof(change) }
                    if report.notInTotal > 0 { proof(CheckInWords.notInTotal(report.notInTotal), muted: true) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("checkInPaid")
                Perforation()
                proof(CheckInWords.decisions(report))
                if let finding = report.finding {
                    Perforation()
                    proof(CheckInWords.finding(finding, in: report))
                }
                Perforation()
                proof(CheckInWords.coming(report))
                if let running = report.running {
                    proof(CheckInWords.running(running), muted: true)
                }
            }
        }
    }

    private func proof(_ text: String, muted: Bool = false) -> some View {
        Facts(text)
            .font(.proof(.footnote))
            .foregroundStyle(muted ? Color.paperMuted : Color.paperInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
