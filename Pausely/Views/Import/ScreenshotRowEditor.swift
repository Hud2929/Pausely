import SwiftUI

/// Correct one row of the screenshot review (2026-11-29): its name, price, how often and day, on one sheet. Opened from
/// the row's pencil, or from its price with the price ready to type. It replaces the price sheet the review used, which
/// corrected only the price and how often.
struct ScreenshotRowEditor: View {
    /// The row as the review shows it (how often as the listed subscription has it, when Pausely only assumed one).
    let item: ScreenshotParser.DetectedItem
    var focusesAmount = false
    let onSave: (ScreenshotRowEdit) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var direction
    @State private var edit: ScreenshotRowEdit
    @FocusState private var focus: Field?
    private enum Field { case name, amount }

    init(item: ScreenshotParser.DetectedItem, focusesAmount: Bool = false, onSave: @escaping (ScreenshotRowEdit) -> Void) {
        self.item = item
        self.focusesAmount = focusesAmount
        self.onSave = onSave
        _edit = State(initialValue: ScreenshotRowEdit(item))
    }

    private var priceQuestion: String {
        switch edit.frequency {
        case .monthly: L10n.string("What do you pay each month?")
        case .yearly: L10n.string("What do you pay each year?")
        case .weekly, .biweekly, .quarterly, .semiannual: L10n.string("What do you pay each time?")
        }
    }

    private var priceLabel: String {
        switch edit.frequency {
        case .monthly: L10n.string("Price each month")
        case .yearly: L10n.string("Price each year")
        case .weekly: L10n.string("Price each week")
        case .biweekly, .quarterly, .semiannual: L10n.string("Price")
        }
    }

    /// What the row's day is called: the charge it was, the day a trial ends, or the renewal to come.
    private var dayTitle: String {
        switch edit.day {
        case .charged: L10n.string("Charged on")
        case .due: item.isTrial ? L10n.string("Trial ends") : L10n.string("Next renewal")
        }
    }

    var body: some View {
        ScrollView {
            form
        }
        .readableScroll()
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
        .presentationBackground(Color.inkRaised)
    }

    private var form: some View {
        let range = ScreenshotRowEdit.range(for: edit.day, now: Date(), calendar: .billing)
        return VStack(alignment: .leading, spacing: 20) {
            // A way out that is not a swipe; what was typed is dropped.
            LeaveButton("Cancel") { dismiss() }
                .accessibilityIdentifier("priceCancelButton")
            Text("Correct this row")
                .font(.question(.title3))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            field(L10n.string("Name")) {
                TextField(text: $edit.name, prompt: Hint.text(item.name), axis: .vertical) { EmptyView() }
                    .lineLimit(1...3)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.inkText)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .amount }
                    .returnMovesOn(from: $edit.name) { focus = .amount }
                    .accessibilityLabel(Text("Name"))
                    .accessibilityHint(Text("As it will read on your list"))
                    .accessibilityIdentifier("rowEditName")
            }

            field(priceQuestion) {
                HStack(spacing: 10) {
                    // The figure alone, as the add form writes it: the currency sits beside the field.
                    TextField(text: $edit.amountText,
                              prompt: item.amount.map { Hint.text(AmountText.text(for: $0, currency: edit.currency)) }) { EmptyView() }
                        .keyboardType(.decimalPad)
                        // In a right-to-left layout the figure sits beside its currency, as on the price sheet.
                        .multilineTextAlignment(direction == .rightToLeft ? .trailing : .leading)
                        .font(.proof(.title3, weight: .medium))
                        .foregroundStyle(Color.inkText)
                        .focused($focus, equals: .amount)
                        .accessibilityLabel(Text(verbatim: priceLabel))
                        .accessibilityHint(item.amount.map {
                            Text(verbatim: L10n.string("Leave empty to keep \(MoneyFormat.string($0, edit.currency, locale: L10n.locale))"))
                        } ?? Text(verbatim: ""))
                        .accessibilityIdentifier("priceField")
                    // The currency, from the app's list, as the add form offers it: a misread mark is corrected here.
                    Menu {
                        ForEach(CurrencyManager.shared.currencies, id: \.code) { option in
                            Button {
                                edit.currency = option.code
                            } label: {
                                if option.code == MoneyFormat.normalizedCode(edit.currency) {
                                    Label("\(option.code) · \(option.localizedName())", systemImage: "checkmark")
                                } else {
                                    Text("\(option.code) · \(option.localizedName())")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: MoneyFormat.normalizedCode(edit.currency))
                                .font(.proof(.subheadline))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Color.inkTextMuted)
                        .tapArea(.trailing)
                    }
                    .accessibilityLabel(Text("Currency, \(MoneyFormat.normalizedCode(edit.currency))"))
                    .accessibilityIdentifier("rowEditCurrency")
                }
            }

            // The screenshot showed no price (Apple's list may not): the plans the service's own page lists, to tap.
            if let suggestion = edit.planChoices(region: PriceAdvice.deviceRegion, rates: CurrencyManager.shared.ratesTable) {
                PriceChoices(suggestion: suggestion,
                             chosen: PriceAdvice.chosen(in: suggestion, typed: edit.typedAmount, typedNothing: false,
                                                        frequency: edit.frequency)) { plan in
                    edit.pick(plan)
                    focus = nil
                }
            }

            VStack(spacing: 0) {
                row(L10n.string("Billing cycle")) {
                    Picker(L10n.string("Billing cycle"), selection: $edit.frequency) {
                        ForEach(BillingFrequency.allCases) { frequency in
                            Text(verbatim: frequency.displayName).tag(frequency)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Color.inkText)
                    .labelsHidden()
                    .accessibilityLabel(Text("Billing cycle"))
                    .accessibilityHint(Text("How often it is charged"))
                    .accessibilityIdentifier("priceFrequencyPicker")
                }
                Hairline()
                row(dayTitle) {
                    OptionalDatePicker(title: dayTitle, date: $edit.date, earliest: range.earliest, latest: range.latest,
                                       allowClear: true)
                        .accessibilityHint(edit.day == .charged ? Text("Today or earlier") : Text("Today or later"))
                        .accessibilityIdentifier("rowEditDate")
                }
            }

            Button {
                onSave(edit)
                dismiss()
            } label: { Text("Save") }
                .buttonStyle(.ink)
                .disabled(!edit.canSave)
                .accessibilityIdentifier("priceSaveButton")
        }
        .padding(.horizontal, Layout.margin)
        .padding(.bottom, Layout.margin)
        .padding(.top, 8)
        .onAppear { if focusesAmount { focus = .amount } }
    }

    /// A field under its caption, on a raised tile as the price sheet draws its field. The caption is read as it is
    /// shown, before the field (hidden, the audit counts it as text VoiceOver cannot reach).
    private func field<Content: View>(_ caption: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: caption)
                .font(.subheadline)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            content()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .background(Color.inkLifted, in: RoundedRectangle(cornerRadius: Layout.tileRadius, style: .continuous))
        }
    }

    /// A label and its control, side by side and stacked at the accessibility sizes, as the add form draws them.
    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        AdaptiveRow(alignment: .center) {
            Text(verbatim: title)
                .font(.body)
                .foregroundStyle(Color.inkText)
                .accessibilityHidden(true)
        } value: {
            content()
        }
        .frame(minHeight: 54)
    }
}
