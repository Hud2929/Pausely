import SwiftUI

/// Shows active subscriptions grouped and sorted by payment card ("Billed to"), with monthly totals
/// per card and quick management of saved cards for one-tap reuse on new subscriptions.
struct PaymentCardsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var methodStore = PaymentMethodStore.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared

    @State private var selectedSubscription: Subscription?
    @State private var sortOrder: PaymentMethodGrouping.SortOrder = .alphabetical
    @State private var newCardName = ""
    @FocusState private var addingCardFocused: Bool

    private var sections: [PaymentMethodGrouping.CardSection] {
        PaymentMethodGrouping.sections(for: store.subscriptions,
                                       order: sortOrder,
                                       currency: currencyManager.selectedCurrency,
                                       rates: currencyManager.rates)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        ScreenTitle(text: L10n.string("By payment type"))
                        Text("Every active subscription sorted by the card or account it bills to.")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if !sections.isEmpty {
                            HStack(spacing: 8) {
                                sortPill(L10n.string("A–Z"), selected: sortOrder == .alphabetical, id: "cardsSortAZ") {
                                    sortOrder = .alphabetical
                                }
                                sortPill(L10n.string("By total"), selected: sortOrder == .highestTotal, id: "cardsSortTotal") {
                                    sortOrder = .highestTotal
                                }
                                Spacer()
                            }
                            .padding(.top, 8)
                        }
                    }

                    if sections.isEmpty {
                        Text("No active subscriptions yet.")
                            .font(.body)
                            .foregroundStyle(Color.inkTextMuted)
                            .padding(.top, 8)
                    } else {
                        PaymentCardSectionsList(sections: sections,
                                                currency: currencyManager.selectedCurrency,
                                                onSelect: { selectedSubscription = $0 })
                    }

                    savedCardsSection
                }
                .padding(.horizontal, Layout.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .readableScroll()
            .scrollDismissesKeyboard(.interactively)
            .inkScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.gold)
                        .accessibilityIdentifier("cardsDoneButton")
                }
            }
            .sheet(item: $selectedSubscription) { sub in
                SubscriptionManagementView(subscription: sub)
                    .presentationSizing(.page)
            }
        }
        .preferredColorScheme(.dark)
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

    private var savedCardsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Saved cards")
                .font(.headline)
                .foregroundStyle(Color.gold)
                .accessibilityAddTraits(.isHeader)

            Text("Save a card once and tap it whenever you add a new subscription.")
                .font(.footnote)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                InkTextField(placeholder: "", text: $newCardName, autocapitalization: .words)
                    .focused($addingCardFocused)
                    .submitLabel(.done)
                    .onSubmit { saveNewCard() }
                    .accessibilityLabel(Text("New card name"))
                    .accessibilityIdentifier("newSavedCardField")

                Button {
                    saveNewCard()
                } label: {
                    Text("Save")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(trimmedNewCard.isEmpty ? Color.inkTextMuted : Color.ink)
                        .padding(.horizontal, 16)
                        .frame(minWidth: Layout.tapTarget, minHeight: 52)
                        .background(trimmedNewCard.isEmpty ? Color.inkLifted : Color.gold,
                                    in: RoundedRectangle(cornerRadius: Layout.tileRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(trimmedNewCard.isEmpty)
                .accessibilityIdentifier("saveNewCardButton")
            }

            Text("For example: Apple, Visa ending in 4242, or PayPal.")
                .font(.footnote)
                .foregroundStyle(Color.inkTextFaint)
                .fixedSize(horizontal: false, vertical: true)

            if !methodStore.savedMethods.isEmpty {
                let orderedSaved = methodStore.savedMethods.sorted { SubscriptionGroups.areInAlphabeticalOrder($0, $1) }
                VStack(spacing: 0) {
                    ForEach(Array(orderedSaved.enumerated()), id: \.element) { index, method in
                        if index > 0 { Hairline() }
                        HStack(spacing: 12) {
                            Image(systemName: "creditcard")
                                .font(.body)
                                .foregroundStyle(Color.gold)
                                .accessibilityHidden(true)
                            Text(verbatim: method)
                                .font(.body)
                                .foregroundStyle(Color.inkText)
                            Spacer(minLength: 8)
                            Button {
                                Feel.selection()
                                methodStore.remove(method)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.inkTextFaint)
                                    .tapArea(.trailing)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: "\(L10n.string("Remove")) \(method)"))
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private var trimmedNewCard: String {
        newCardName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func saveNewCard() {
        guard !trimmedNewCard.isEmpty else { return }
        Feel.tick()
        methodStore.record(trimmedNewCard)
        newCardName = ""
        addingCardFocused = false
    }
}

/// Reusable Luxury Noir grouped list shared by `PaymentCardsView` and `SubscriptionsView` ("By payment type" / "By cycle").
struct PaymentCardSectionsList: View {
    let sections: [PaymentMethodGrouping.CardSection]
    let currency: String
    var symbol: String = "creditcard.fill"
    var showsAnnualForYearly: Bool = false
    let onSelect: (Subscription) -> Void

    private func headerTotal(for section: PaymentMethodGrouping.CardSection) -> String {
        if showsAnnualForYearly, section.cardName == L10n.string("Annual") {
            let yearly = MoneyFormat.total(section.annualTotal, currency, converted: section.isConverted)
            return BillingFrequency.yearly.pricedShort(yearly)
        }
        let monthly = MoneyFormat.total(section.monthlyTotal, currency, converted: section.isConverted)
        return BillingFrequency.monthly.pricedShort(monthly)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: section.cardName == nil ? "creditcard.trianglebadge.exclamationmark" : symbol)
                            .font(.subheadline)
                            .foregroundStyle(section.cardName == nil ? Color.inkTextFaint : Color.gold)
                            .accessibilityHidden(true)
                        Text(verbatim: section.cardName ?? L10n.string("No card set"))
                            .font(.headline)
                            .foregroundStyle(Color.inkText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(verbatim: headerTotal(for: section))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.gold)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.oliveShadow.opacity(0.45))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)

                    ForEach(Array(section.subscriptions.enumerated()), id: \.element.id) { index, sub in
                        if index > 0 { Hairline().padding(.horizontal, 14) }
                        Button {
                            Feel.selection()
                            onSelect(sub)
                        } label: {
                            HStack(spacing: 12) {
                                ServiceLogoView(name: sub.name, category: sub.category, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: sub.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Color.inkText)
                                        .multilineTextAlignment(.leading)
                                    Text(verbatim: sub.billingFrequency.displayName)
                                        .font(.footnote)
                                        .foregroundStyle(Color.inkTextMuted)
                                }
                                Spacer(minLength: 8)
                                Text(verbatim: sub.billingFrequency.pricedShort(sub.chargeText))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Color.inkText)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: "\(sub.name), \(sub.billingFrequency.priced(sub.chargeText))"))
                    }
                }
                .background(Color.inkRaised)
                .clipShape(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                        .stroke(Color.oliveShadow, lineWidth: 1)
                        .allowsHitTesting(false)
                )
            }
        }
    }
}
