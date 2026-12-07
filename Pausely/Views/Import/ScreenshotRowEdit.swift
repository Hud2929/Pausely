import Foundation

/// The person's correction to one row of the review (2026-11-29): its name, price, how often and day. A new name is
/// matched against the catalog again ("netflix" is added as Netflix, with Netflix's logo) and is the name the list is
/// checked against. A day stays on its side of today. Nothing in an edit moves a row between the likely subscriptions
/// and "Other charges", and nothing in it ticks a row: that stays the person's to do.
struct ScreenshotRowEdit: Equatable {
    typealias Item = ScreenshotParser.DetectedItem

    /// What a row's day is: a charge already taken (never after today) or one still to come (never before today).
    enum Day: Equatable { case charged, due }

    var name: String
    /// The price as the field shows it: the row's own to begin with; emptied, the row keeps its own.
    var amountText = ""
    /// The money the price is in: a mark the reader misread ("€" for "£") is corrected here like any other field.
    var currency: String
    var frequency: BillingFrequency
    var date: Date?
    /// A plan tapped in the editor: the price is the person's choice now, even when it is the usual one the row had.
    var pickedPlan = false
    let day: Day
    /// The row as the editor opened on it, how often as the row showed it: what an untouched field is compared with.
    let opened: Item
    private let openedDate: Date?

    init(_ item: Item, now: Date = Date(), calendar: Calendar = .billing) {
        opened = item
        name = item.name
        amountText = item.amount.map { AmountText.text(for: $0, currency: item.currency) } ?? ""
        currency = item.currency
        frequency = item.frequency
        day = Self.day(of: item, now: now, calendar: calendar)
        date = Self.date(of: item)
        openedDate = date
    }

    /// A row with days seen on it is a charge; a dated row is a charge when its day has gone and to come when it has not.
    /// An undated row is a bank's charge, unless it is from Apple's list or a trial, which name the day still to come.
    static func day(of item: Item, now: Date, calendar: Calendar) -> Day {
        if !item.seenOn.isEmpty { return .charged }
        if let date = date(of: item) { return date < calendar.startOfDay(for: now) ? .charged : .due }
        return item.paymentMethod == "Apple" || item.isTrial ? .due : .charged
    }

    /// The day the row shows: the last charge seen, the day its trial ends, or its renewal.
    static func date(of item: Item) -> Date? {
        item.seenOn.max() ?? (item.isTrial ? item.trialEndsAt : nil) ?? item.renewalDate
    }

    /// The first and last days that can be chosen: a charge today or before, a day to come today or after.
    static func range(for day: Day, now: Date, calendar: Calendar) -> (earliest: Date?, latest: Date?) {
        let today = calendar.startOfDay(for: now)
        switch day {
        case .charged: return (nil, calendar.date(byAdding: DateComponents(day: 1, second: -1), to: today))
        case .due: return (today, nil)
        }
    }

    /// A day held to its side of today, at noon as the parser keeps its days.
    static func bounded(_ date: Date, day: Day, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now), chosen = calendar.startOfDay(for: date)
        switch day {
        case .charged: return calendar.noon(of: min(chosen, today))
        case .due: return calendar.noon(of: max(chosen, today))
        }
    }

    /// The name as typed, without the spaces around and between its words.
    static func cleaned(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The price in the field, when it reads as one: nil for an empty field.
    var typedAmount: Decimal? {
        guard let amount = AmountText.parse(amountText, currency: currency), amount > 0 else { return nil }
        return amount
    }

    /// The plans to offer under the price: for a row whose price the screenshot did not show (none, or a usual one),
    /// the price book's plans for the service in the field's currency. Nil for a price read from the screenshot.
    func planChoices(region: String?, rates: CurrencyRates, now: Date = Date(), book: PriceBook = .shipped) -> PriceSuggestion? {
        guard opened.amount == nil || opened.usualPriceSite != nil else { return nil }
        return PriceAdvice.suggestion(forServiceNamed: Self.cleaned(name), currency: currency, region: region,
                                      book: book, rates: rates, now: now)
    }

    /// A plan tapped: its price in the field, its billing cycle chosen.
    mutating func pick(_ plan: PlanChoice, locale: Locale = L10n.locale) {
        let filling = PriceAdvice.filling(with: plan, locale: locale)
        amountText = filling.amountText
        frequency = filling.frequency
        pickedPlan = true
    }

    /// Saved only with a name, and a price that reads as one when anything was typed for it.
    var canSave: Bool {
        !Self.cleaned(name).isEmpty && (amountText.trimmingCharacters(in: .whitespaces).isEmpty || typedAmount != nil)
    }

    /// `item` with the edit made. `rows` is every row on the review: a renamed row takes an id none of the others has, so a
    /// later screenshot of its old name comes in as a row of its own.
    func applied(to item: Item, among rows: [Item], catalog: MerchantCatalog, now: Date = Date(),
                 calendar: Calendar = .billing) -> Item {
        var out = item
        let typed = Self.cleaned(name)
        if !typed.isEmpty, typed != item.name {
            let resolved = ScreenshotParser.resolveService(typed, catalog: catalog)
            if resolved.isKnown {
                out.name = resolved.name
                out.category = resolved.category
            } else {
                out.name = typed
                // A name the catalog does not know keeps no category from the service it replaces.
                if ScreenshotParser.resolveService(item.name, catalog: catalog).isKnown {
                    out.category = SubscriptionCategory.other.displayName
                }
            }
            if out.name != item.name { out.id = Self.id(for: out.name, item: item, among: rows) }
        }
        // A price or a currency the person set is theirs: neither is a guess any more, nor a usual price.
        if let amount = typedAmount, amount != item.amount {
            out.amount = amount
            out.currencyAssumed = false
            out.usualPriceSite = nil
        }
        if MoneyFormat.normalizedCode(currency) != MoneyFormat.normalizedCode(item.currency) {
            out.currency = MoneyFormat.normalizedCode(currency)
            out.currencyAssumed = false
            out.usualPriceSite = nil
        }
        if pickedPlan, typedAmount != nil { out.usualPriceSite = nil }
        if frequency != opened.frequency {
            out.frequency = frequency
            out.periodAssumed = false
            // "Every 4 weeks" and "every 2 months" were how it was counted; the person has now said how often.
            if out.doubt == .everyFourWeeks || out.doubt == .everyTwoMonths { out.doubt = nil }
        }
        if !Self.sameDay(date, openedDate, calendar) {
            if let picked = date {
                let chosen = Self.bounded(picked, day: day, now: now, calendar: calendar)
                switch day {
                case .charged:
                    // The day shown was the last charge seen: that one is moved, and the ones before it stay.
                    let earlier = item.seenOn.sorted().dropLast()
                    out.seenOn = earlier.filter { calendar.startOfDay(for: $0) < calendar.startOfDay(for: chosen) } + [chosen]
                    out.trialEndsAt = nil
                case .due:
                    out.seenOn = []
                    if item.isTrial { out.trialEndsAt = chosen }
                }
                out.renewalDate = chosen
            } else {
                out.renewalDate = nil
                out.seenOn = []
                out.trialEndsAt = nil
            }
        }
        return out
    }

    private static func sameDay(_ a: Date?, _ b: Date?, _ calendar: Calendar) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (a?, b?): calendar.isDate(a, inSameDayAs: b)
        default: false
        }
    }

    /// The name in lower case, as the parser makes a row's id, numbered when another row already has it.
    private static func id(for name: String, item: Item, among rows: [Item]) -> String {
        let taken = Set(rows.map(\.id)).subtracting([item.id])
        let base = name.lowercased()
        guard taken.contains(base) else { return base }
        return (2...).lazy.map { "\(base) \($0)" }.first { !taken.contains($0) } ?? base
    }
}

/// The row an editor is open on, and how it was opened: from tapping a row with no price, which was a tick asked for
/// (`ticksOnSave`), or from the row's pencil or price.
struct ScreenshotRowEditing: Identifiable {
    var id: String { item.id }
    let item: ScreenshotParser.DetectedItem
    var focusesAmount = false
    var ticksOnSave = false
}
