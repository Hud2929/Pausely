import Foundation

/// One plan as an add form offers it: tap it and its price and period fill the form.
struct PlanChoice: Equatable, Identifiable {
    let plan: String
    let amount: Decimal
    let currency: String
    /// Monthly or yearly: a yearly plan tapped sets the form's billing cycle to yearly.
    let frequency: BillingFrequency
    /// True for a price worked out from another country's (converted, or Germany's for another euro
    /// country). It is never filled in by itself.
    let isApproximate: Bool

    var id: String { plan + "|" + frequency.rawValue }
}

/// What an add form can say about a service's price.
struct PriceSuggestion: Equatable {
    enum Kind: Equatable {
        /// Read for the person's own country, in the currency the form is in.
        case exact
        /// Worked out from the price in `market.country`.
        case about
    }

    let kind: Kind
    /// Every plan, in the order the page lists them.
    let choices: [PlanChoice]
    /// The plan filled in before the person types: the only plan, or the one the page marked as
    /// usual. Never an approximate one.
    let prefill: PlanChoice?
    /// Where the figures were read: the page, the day, the country.
    let market: PriceBook.Market

    /// Whether the plans are offered one by one. A single plan read for the person's country is
    /// simply filled in, as before.
    var offersChoices: Bool { kind == .about || choices.count > 1 }
}

/// Which prices an add form offers for a service, and from where. Pure: the book, the rates, the
/// person's region and today are all passed in.
enum PriceAdvice {
    /// A price read more than this long ago is not offered.
    static let freshFor = DateComponents(month: 12)

    /// The country whose prices are a currency's own when the person's region has none for it.
    static let homeCountry: [String: String] = [
        "USD": "US", "CAD": "CA", "GBP": "GB", "AUD": "AU", "KRW": "KR", "JPY": "JP", "MXN": "MX",
    ]

    /// Euro countries the book reads, in the order one stands in for another euro country.
    static let euroCountries = ["DE", "FR", "ES"]

    /// Where an approximate price is worked out from: the US first, then the rest.
    static let aboutOrder = ["US", "CA", "GB", "DE", "FR", "ES", "AU", "JP", "KR", "MX"]

    /// The person's region, for the screens ("US", "KR"), from the iPhone's Region setting.
    static var deviceRegion: String? { L10n.locale.region?.identifier }

    /// The market a person is in for this service, and whether its figures are only "about" theirs.
    ///
    /// Their own region when the book has it in the currency they chose; otherwise the one country
    /// that uses that currency. For the euro: Germany, France or Spain when that is their region; any
    /// other euro country gets Germany's price, as an approximate one.
    static func market(for service: PriceBook.Service, currency: String, region: String?,
                       now: Date) -> (market: PriceBook.Market, approximate: Bool)? {
        let code = MoneyFormat.normalizedCode(currency)
        let markets = service.markets.filter { isFresh($0, now: now) }
        func find(_ country: String) -> PriceBook.Market? {
            markets.first { $0.country == country && MoneyFormat.normalizedCode($0.currency) == code }
        }
        if let region = region?.uppercased(), let own = find(region) { return (own, false) }
        if code == "EUR" {
            return euroCountries.lazy.compactMap(find).first.map { ($0, true) }
        }
        return homeCountry[code].flatMap(find).map { ($0, false) }
    }

    /// What to offer for `name` in `currency`: exact prices, approximate ones, or nil when nothing is known.
    /// Plans are named for a reader of `language` (`shownNames`).
    static func suggestion(forServiceNamed name: String, currency: String, region: String?,
                           book: PriceBook = .shipped, rates: CurrencyRates, now: Date = Date(),
                           language: String? = PriceAdvice.appLanguage) -> PriceSuggestion? {
        guard let service = book.service(named: name) else { return nil }
        let code = MoneyFormat.normalizedCode(currency)
        if let found = market(for: service, currency: code, region: region, now: now) {
            let names = shownNames(found.market, language: language)
            let choices = zip(found.market.plans, names).map { plan, shown in
                PlanChoice(plan: shown, amount: plan.price, currency: code, frequency: plan.period.frequency,
                           isApproximate: found.approximate)
            }
            if found.approximate {
                return PriceSuggestion(kind: .about, choices: choices, prefill: nil, market: found.market)
            }
            let usual = found.market.plans.count == 1 ? found.market.plans.first : found.market.standardPlan
            let prefill = usual.flatMap { plan in found.market.plans.firstIndex(of: plan) }.map { choices[$0] }
            return PriceSuggestion(kind: .exact, choices: choices, prefill: prefill, market: found.market)
        }
        // No price for this currency: one read elsewhere, converted with the app's rates.
        let fresh = service.markets.filter { isFresh($0, now: now) }
        guard let source = aboutOrder.lazy.compactMap({ country in fresh.first { $0.country == country } }).first
                ?? fresh.first else { return nil }
        var choices: [PlanChoice] = []
        for (plan, shown) in zip(source.plans, shownNames(source, language: language)) {
            guard let converted = rates.convert(plan.price, from: source.currency, to: code) else { return nil }
            choices.append(PlanChoice(plan: shown, amount: AmountText.roughly(converted, currency: code),
                                      currency: code, frequency: plan.period.frequency, isApproximate: true))
        }
        return PriceSuggestion(kind: .about, choices: choices, prefill: nil, market: source)
    }

    /// The language the app is showing ("ko", "en"): the one chosen in Settings → Language, or the one the
    /// iPhone's languages picked from those the app has.
    static var appLanguage: String? {
        (L10n.chosenLanguage ?? Bundle.main.preferredLocalizations.first)
            .map { String($0.prefix { $0 != "-" && $0 != "_" }) }
    }

    /// Each plan's name as a reader of `language` sees it, in the market's order. A reader of the market's
    /// own language gets its words ("광고형 스탠다드"); anyone else the name as the research wrote it ("광고형
    /// 스탠다드 (Standard with ads)", "Standard with ads"). Two plans that would read alike (Microsoft 365
    /// Personal, sold by the month and by the year) are told apart by how often each is charged.
    static func shownNames(_ market: PriceBook.Market, language: String?) -> [String] {
        let ownLanguage = language != nil && language == market.language
        let names = market.plans.map { ownLanguage ? ($0.local ?? $0.name) : $0.name }
        return zip(market.plans, names).map { plan, name in
            names.filter { $0 == name }.count > 1 ? "\(name) (\(plan.period.frequency.displayName))" : name
        }
    }

    /// Whether a market's prices are recent enough to offer: read no more than 12 months before `now`.
    static func isFresh(_ market: PriceBook.Market, now: Date) -> Bool {
        guard let read = market.checkedDate,
              let expires = Calendar(identifier: .gregorian).date(byAdding: freshFor, to: read) else { return false }
        return now <= expires
    }

    /// The amount a form saves when nothing was typed: the filled-in plan, when the form's billing cycle
    /// and currency are that plan's.
    static func typical(_ suggestion: PriceSuggestion?, frequency: BillingFrequency, currency: String) -> Decimal? {
        guard let plan = suggestion?.prefill, plan.frequency == frequency,
              MoneyFormat.normalizedCode(plan.currency) == MoneyFormat.normalizedCode(currency) else { return nil }
        return plan.amount
    }

    /// What tapping a plan puts in a form: its price as the amount field writes it, and its billing
    /// cycle (a yearly plan makes the form yearly).
    static func filling(with plan: PlanChoice, locale: Locale = L10n.locale) -> (amountText: String, frequency: BillingFrequency) {
        (AmountText.text(for: plan.amount, currency: plan.currency, locale: locale), plan.frequency)
    }

    /// The choice the form now holds, for its tick: the one whose price was typed or tapped, or the
    /// filled-in one while nothing is typed.
    static func chosen(in suggestion: PriceSuggestion, typed: Decimal?, typedNothing: Bool,
                       frequency: BillingFrequency) -> PlanChoice? {
        if typedNothing {
            return suggestion.prefill.flatMap { $0.frequency == frequency ? $0 : nil }
        }
        guard let typed else { return nil }
        return suggestion.choices.first {
            $0.frequency == frequency && AmountText.rounded($0.amount, currency: $0.currency) == typed
        }
    }

    /// A plan's price as its row says it: "₩13,500 a month", or "About ₩26,500 a month" when approximate.
    static func priceText(_ choice: PlanChoice) -> String {
        let money = MoneyFormat.string(choice.amount, choice.currency)
        guard choice.isApproximate else { return choice.frequency.priced(money) }
        return choice.frequency == .yearly ? L10n.string("About \(money) a year") : L10n.string("About \(money) a month")
    }

    /// The quiet line under the choices: where the figures come from and the day they were read.
    static func sourceLine(for suggestion: PriceSuggestion) -> String {
        let read = suggestion.market.checkedDate.map { L10n.day($0) } ?? suggestion.market.checked
        let from = L10n.string("From \(suggestion.market.sourceSite), checked \(read).")
        guard suggestion.kind == .about else { return from }
        return L10n.sentences([basedOn(suggestion.market.country), from])
    }

    /// "Based on the US price.": which country an approximate price comes from.
    static func basedOn(_ country: String) -> String {
        switch country {
        case "US": return L10n.string("Based on the US price.")
        case "CA": return L10n.string("Based on the Canadian price.")
        case "GB": return L10n.string("Based on the UK price.")
        case "DE": return L10n.string("Based on the price in Germany.")
        case "FR": return L10n.string("Based on the price in France.")
        case "ES": return L10n.string("Based on the price in Spain.")
        case "AU": return L10n.string("Based on the Australian price.")
        case "KR": return L10n.string("Based on the Korean price.")
        case "JP": return L10n.string("Based on the Japanese price.")
        case "MX": return L10n.string("Based on the Mexican price.")
        default: return L10n.string("Based on the price in another country.")
        }
    }
}
