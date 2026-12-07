import SwiftUI

/// Primary sort modes on the Subscriptions tab: every dimension has its own 1-tap button.
enum SubscriptionListMode: Equatable {
    case alphabetical
    case annualVsMonthly
    case byCategory
    case byCost
    case byCard

    var isGrouped: Bool {
        switch self {
        case .annualVsMonthly, .byCategory, .byCard: return true
        case .alphabetical, .byCost: return false
        }
    }

    var sectionSymbol: String {
        switch self {
        case .annualVsMonthly: return "calendar"
        case .byCategory: return "folder.fill"
        case .byCard: return "creditcard.fill"
        case .alphabetical, .byCost: return "list.bullet"
        }
    }

    /// By cost lists by spend until the person chooses A–Z.
    static let defaultCostSort: SubscriptionGroups.SortOrder = .highestTotal

    /// How the rows of a list without groups of its own are ordered: by name, except under By cost, where
    /// the person chooses A–Z or by spend (the owner, 2026-12-06: "When you filter by cost it needs to
    /// sort the list alpha or by spend").
    func rowOrder(costSort: SubscriptionGroups.SortOrder) -> SubscriptionGroups.SortOrder {
        self == .byCost ? costSort : .alphabetical
    }
}

/// Luxury Noir sort bar with dedicated buttons for A–Z, Annual vs. monthly, By category, By cost,
/// and By payment type, plus contextual sub-controls (Annual/Monthly filter, and A–Z vs. By spend).
struct SubscriptionSortBar: View {
    @Binding var mode: SubscriptionListMode
    @Binding var cadenceFilter: PaymentMethodGrouping.CadenceFilter
    @Binding var groupSort: PaymentMethodGrouping.SortOrder
    @Binding var costSort: SubscriptionGroups.SortOrder

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    pill(L10n.string("A–Z"), selected: mode == .alphabetical, id: "listModeAZ") {
                        mode = .alphabetical
                    }
                    pill(L10n.string("Annual vs. monthly"), selected: mode == .annualVsMonthly, id: "listModeAnnualMonthly") {
                        mode = .annualVsMonthly
                    }
                    pill(L10n.string("By category"), selected: mode == .byCategory, id: "listModeByCategory") {
                        mode = .byCategory
                    }
                    pill(L10n.string("By cost"), selected: mode == .byCost, id: "listModeByCost") {
                        mode = .byCost
                    }
                    pill(L10n.string("By payment type"), selected: mode == .byCard, id: "listModeByCard") {
                        mode = .byCard
                    }
                }
            }

            if mode == .annualVsMonthly {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        subPill(L10n.string("All"), selected: cadenceFilter == .all, id: "cadenceAll") {
                            cadenceFilter = .all
                        }
                        subPill(L10n.string("Annual"), selected: cadenceFilter == .annual, id: "cadenceAnnual") {
                            cadenceFilter = .annual
                        }
                        subPill(L10n.string("Monthly"), selected: cadenceFilter == .monthly, id: "cadenceMonthly") {
                            cadenceFilter = .monthly
                        }
                        subPill(L10n.string("By spend"), selected: groupSort == .highestTotal, id: "cadenceByCost") {
                            groupSort = groupSort == .highestTotal ? .alphabetical : .highestTotal
                        }
                    }
                }
            } else if mode == .byCategory || mode == .byCard {
                HStack(spacing: 8) {
                    subPill(L10n.string("A–Z"), selected: groupSort == .alphabetical, id: "groupSortAZ") {
                        groupSort = .alphabetical
                    }
                    subPill(L10n.string("By spend"), selected: groupSort == .highestTotal, id: "groupSortCost") {
                        groupSort = .highestTotal
                    }
                    Spacer()
                }
            } else if mode == .byCost {
                HStack(spacing: 8) {
                    subPill(L10n.string("A–Z"), selected: costSort == .alphabetical, id: "costSortAZ") {
                        costSort = .alphabetical
                    }
                    subPill(L10n.string("By spend"), selected: costSort == .highestTotal, id: "costSortSpend") {
                        costSort = .highestTotal
                    }
                    Spacer()
                }
            }
        }
    }

    private func pill(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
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

    private func subPill(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            Feel.selection()
            withAnimation(Motion.unlessReduced(Motion.touch)) { action() }
        } label: {
            Text(verbatim: title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? Color.gold : Color.inkTextMuted)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(selected ? Color.oliveShadow.opacity(0.6) : Color.inkRaised, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.gold.opacity(0.75) : Color.oliveShadow, lineWidth: 1))
                .tapArea(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(id)
    }
}
