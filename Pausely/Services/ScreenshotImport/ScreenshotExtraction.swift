import CoreGraphics
import Foundation

/// Price/frequency pairing, LTR + RTL row name extraction, bank descriptor cleanup, and plan-subtitle
/// detection for `ScreenshotParser`. Kept separate from page layout orchestration in `ScreenshotParser.swift`.
extension ScreenshotParser {

    struct PriceMatch {
        let amount: Decimal
        let currency: String
        let range: NSRange
        /// Earliest and latest price spans on the line so LTR/RTL name slicing skips all price tokens
        /// (e.g. "Netflix  Was $22.99  Now $15.49/mo" slices before "$22.99", not before "$15.49").
        let earliestRange: NSRange
        let latestRange: NSRange
        /// No currency of its own (a bare "$"): the reader's currency was taken.
        var currencyAssumed = false
    }

    struct RowName {
        let name: String
        let date: Date?
        let paymentMethod: String?
        /// The bank's words in front of the name say it repeats ("RECURRING PAYMENT", "PRLV SEPA").
        var repeats = false
    }

    private static let discountedLeadRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:was|save|off|discount|rabatt|remise|descuento)\W{0,3}$"#
    )

    /// Words of an offer, under which two prices on a line keep their old reading ("Was $22.99 Now $15.49").
    private static let promoWords = try? NSRegularExpression(
        pattern: #"(?i)\b(?:was|now|save|then|regular(?:ly)?|intro|promo|instead|statt|jetzt|danach|maintenant|ensuite|avant|ahora|antes|después)\b"#
    )

    /// Extracts the active charge price AND pairs it with its own adjacent frequency when a line
    /// shows multiple prices (e.g. "Was $19.99 Now $14.99/mo" or "$6.99/mo ($83.88/year)").
    /// On a bank's row (`bankRow`) a second figure is the running balance: the charge is the figure beside the name.
    static func extractPriceAndFrequency(in text: String, defaultCurrency: String,
                                         bankRow: Bool = false) -> (price: PriceMatch?, frequency: BillingFrequency?) {
        let figures = statementMoneyFigures(in: text)
        let ns = text as NSString
        var valid: [(match: PriceMatch, localFreq: BillingFrequency?, isDiscounted: Bool, isBilledTotal: Bool)] = []

        for (i, fig) in figures.enumerated() {
            let decided = figureCurrency(fig.money, written: ns.substring(with: fig.range), reader: defaultCurrency)
            let currency = decided.code
            let maxCap = largestCharge(in: currency)
            guard fig.money.amount > 0, fig.money.amount < maxCap else { continue }

            let leadStart = max(0, fig.range.location - 18)
            let lead = ns.substring(with: NSRange(location: leadStart, length: fig.range.location - leadStart))
            let isDiscounted = discountedLeadRegex?.firstMatch(in: lead, range: NSRange(location: 0, length: (lead as NSString).length)) != nil
            let isBilledTotal = lead.lowercased().contains("billed") || lead.lowercased().contains("charged")

            let afterStart = fig.range.location + fig.range.length
            let nextStart = i + 1 < figures.count ? figures[i + 1].range.location : ns.length
            let afterLen = max(0, min(nextStart - afterStart, 22))
            let after = ns.substring(with: NSRange(location: afterStart, length: afterLen)).lowercased()
            let localFreq = extractFrequency(in: after)

            valid.append((PriceMatch(amount: fig.money.amount, currency: currency, range: fig.range,
                                     earliestRange: fig.range, latestRange: fig.range, currencyAssumed: decided.assumed),
                          localFreq, isDiscounted, isBilledTotal))
        }
        if valid.isEmpty, bankRow, let bare = markedBareAmount(in: text, reader: defaultCurrency) { return (bare, nil) }
        guard !valid.isEmpty else { return (nil, nil) }
        let earliest = valid.first!.match.range
        let latest = valid.last!.match.range
        func wrap(_ picked: (match: PriceMatch, localFreq: BillingFrequency?, isDiscounted: Bool, isBilledTotal: Bool)) -> (PriceMatch, BillingFrequency?) {
            let m = PriceMatch(amount: picked.match.amount, currency: picked.match.currency,
                               range: picked.match.range, earliestRange: earliest, latestRange: latest,
                               currencyAssumed: picked.match.currencyAssumed)
            return (m, picked.localFreq)
        }
        if valid.count == 1 {
            return wrap(valid[0])
        }
        if bankRow, !valid.contains(where: { $0.isDiscounted || $0.isBilledTotal || $0.localFreq == .yearly }),
           promoWords?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) == nil {
            if let own = valid.first(where: { $0.localFreq != nil }), valid.filter({ $0.localFreq != nil }).count == 1 { return wrap(own) }
            let nameFirst = ns.substring(to: earliest.location).contains(where: \.isLetter)
            return wrap(nameFirst ? valid[0] : valid[valid.count - 1])
        }
        if let billed = valid.first(where: { !$0.isDiscounted && ($0.isBilledTotal || $0.localFreq == .yearly) }) {
            return wrap(billed)
        }
        if let active = valid.last(where: { !$0.isDiscounted }) {
            return wrap(active)
        }
        return wrap(valid[0])
    }

    private static let trailingFrequencyPrefix = try? NSRegularExpression(
        pattern: #"^\s*(?:/\s*(?:month|mo|m|year|yr|y|week|wk|w|2wk|3mo|6mo|monat|jahr|woche|mois|an|année|semaine|mes|año|semana|月|年|週|شهر|سنة|أسبوع)|(?:per|a)\s+(?:month|year|week))\b"#,
        options: [.caseInsensitive]
    )

    static func extractRowNameAndDate(from line: VisualLine,
                                      price: PriceMatch,
                                      catalog: MerchantCatalog,
                                      now: Date,
                                      calendar: Calendar,
                                      bankRow: Bool = false) -> RowName? {
        let ns = line.text as NSString
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—−·•|:"))

        var prefixDate: Date?
        // 1. Standard LTR layout: Name (optionally preceded by a bank date) before the earliest price.
        if price.earliestRange.location > 1 {
            var rawPrefix = ns.substring(to: price.earliestRange.location).trimmingCharacters(in: trimSet)
            // Strip trailing promo connector ("Netflix  Was $22.99 Now $15.49" -> "Netflix").
            rawPrefix = rawPrefix.replacingOccurrences(
                of: #"(?<=\S)\s+(?:was|now|from|only|just|starting\s+at|ab|nur|jetzt|war|statt|vorher|dès|seulement|maintenant|avant|desde|solo|ahora|antes)$"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            ).trimmingCharacters(in: trimSet)
            let stripped = stripLeadingDate(from: rawPrefix, now: now, calendar: calendar)
            var candidate = stripped.remainder.trimmingCharacters(in: trimSet)
            var date = stripped.date, repeats = false
            if bankRow {
                let bank = bankName(candidate, now: now, calendar: calendar, catalog: catalog)
                candidate = bank.text
                date = date ?? bank.date
                repeats = bank.repeats
            }
            if let cleaned = cleanCandidateServiceName(candidate) {
                let lower = cleaned.name.lowercased()
                if !startsWithDateOrBillingKeyword(lower, bankRow: bankRow) {
                    let resolved = resolveService(cleaned.name, catalog: catalog)
                    if resolved.isKnown || isPlausibleTitle(cleaned.name, bankRow: bankRow) {
                        return RowName(name: cleaned.name, date: date, paymentMethod: cleaned.paymentMethod, repeats: repeats)
                    }
                }
            } else if let d = extractDateInfo(in: rawPrefix, now: now, calendar: calendar).date {
                // 3-column RTL layout ("14 ديسمبر  49.99 ر.س.  Netflix"): prefix is purely a date, name follows price.
                prefixDate = d
            }
        }

        // 2. RTL / price-first layout (e.g. Arabic screenshot: "49.99 ر.س./شهر  Netflix" or "14 ديسمبر  49.99 ر.س.  Netflix").
        let afterLoc = price.latestRange.location + price.latestRange.length
        if (price.earliestRange.location <= 2 || prefixDate != nil), afterLoc < ns.length {
            var tail = ns.substring(from: afterLoc)
            if let m = trailingFrequencyPrefix?.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) {
                tail = (tail as NSString).substring(from: m.range.location + m.range.length)
            }
            tail = tail.trimmingCharacters(in: trimSet)
            let strippedTail = stripLeadingDate(from: tail, now: now, calendar: calendar)
            let rtlCandidate = strippedTail.remainder.trimmingCharacters(in: trimSet)
            if let cleaned = cleanCandidateServiceName(rtlCandidate) {
                let lower = cleaned.name.lowercased()
                if !startsWithDateOrBillingKeyword(lower, bankRow: bankRow), !isChromeNoise(cleaned.name, lower: lower), !isRowLabel(lower) {
                    let resolved = resolveService(cleaned.name, catalog: catalog)
                    if resolved.isKnown || isPlausibleTitle(cleaned.name) {
                        return RowName(name: cleaned.name, date: strippedTail.date ?? prefixDate, paymentMethod: cleaned.paymentMethod)
                    }
                }
            }
        }

        return nil
    }

    // MARK: - Service Name Cleaning & Classification

    static func resolveService(_ raw: String, catalog: MerchantCatalog)
        -> (name: String, category: String, isKnown: Bool, isSubscription: Bool) {
        let resolved = resolveAsRead(raw, catalog: catalog)
        guard !resolved.isKnown, let other = otherIOrL(raw) else { return resolved }
        let again = resolveAsRead(other, catalog: catalog)
        return again.isKnown ? again : resolved
    }

    private static func resolveAsRead(_ raw: String, catalog: MerchantCatalog)
        -> (name: String, category: String, isKnown: Bool, isSubscription: Bool) {
        // A Japanese or Arabic bank's spelling of a service the catalog has (G6).
        if let latin = latinSpelling(raw) {
            let resolved = resolveService(latin, catalog: catalog)
            if resolved.isKnown { return resolved }
        }
        if let match = catalog.resolve(hint: raw, senderName: raw, senderDomain: ""), match.isKnown {
            let name = addsOnlyAPlan(raw, to: match.displayName) ? spelled(raw, as: match.displayName) : match.displayName
            let category = SubscriptionCategory.matching(match.category).displayName
            return (name, category, true, match.kind != .mixedCommerce)
        }
        if let service = CancelHelp.service(named: raw), !namesAShopNotItsService(raw, service: service.name) {
            let cat = CatalogData.entries.first { $0.name.caseInsensitiveCompare(service.name) == .orderedSame }?.category.displayName
                ?? SubscriptionCategory.other.displayName
            return (service.name, cat, true, true)
        }
        if let entry = catalogEntry(sameAs: raw) {
            return (addsOnlyAPlan(raw, to: entry.name) ? spelled(raw, as: entry.name) : entry.name, entry.category.displayName, true, true)
        }
        // On-device Vision OCR (especially iOS 27 Neural Engine with automatic language detection) can read
        // lowercase "i" in "iCloud+" as Spanish "¡" ("¡Cloud+") or drop a tiny trailing "+" ("iCloud").
        if raw.hasPrefix("¡") {
            let fixedI = "i" + raw.dropFirst()
            let resolvedI = resolveService(fixedI, catalog: catalog)
            if resolvedI.isKnown { return resolvedI }
        }
        if !raw.hasSuffix("+") {
            let withPlus = raw + "+"
            if let match = catalog.resolve(hint: withPlus, senderName: withPlus, senderDomain: ""), match.isKnown {
                let category = SubscriptionCategory.matching(match.category).displayName
                return (match.displayName, category, true, match.kind != .mixedCommerce)
            }
            if let entry = catalogEntry(named: withPlus) {
                return (entry.name, entry.category.displayName, true, true)
            }
        }
        return (raw, SubscriptionCategory.other.displayName, false, false)
    }

    /// The catalog's entries by the first word of their names: `ServiceName.same` only ever matches two names that
    /// share it, so the first match is found without comparing all eight hundred (a bank page is mostly names it
    /// doesn't know, and each was a full scan).
    private static let catalogByFirstWord: [String: [Int]] = {
        var index: [String: [Int]] = [:]
        for (position, entry) in CatalogData.entries.enumerated() {
            if let first = ServiceName.words(entry.name).first { index[first, default: []].append(position) }
        }
        return index
    }()

    /// The first catalog entry that is `raw` by `ServiceName.same`, as a scan of the whole catalog would find it.
    private static func catalogEntry(sameAs raw: String) -> CatalogEntry? {
        guard let first = ServiceName.words(raw).first else {
            return CatalogData.entries.first { ServiceName.same($0.name, raw) }
        }
        return catalogByFirstWord[first]?.lazy.map { CatalogData.entries[$0] }.first { ServiceName.same($0.name, raw) }
    }

    /// The first catalog entry with this name, letter case aside. Two such names have the same words, so the same first word.
    private static func catalogEntry(named name: String) -> CatalogEntry? {
        let equal = { (entry: CatalogEntry) in entry.name.caseInsensitiveCompare(name) == .orderedSame }
        guard let first = ServiceName.words(name).first else { return CatalogData.entries.first(where: equal) }
        return catalogByFirstWord[first]?.lazy.map { CatalogData.entries[$0] }.first(where: equal)
    }

    /// The bank's words around a name, compiled once (`cleanCandidateServiceName(_:)` runs for every row).
    private static let nameTrims: (cutOff: NSRegularExpression?, google: NSRegularExpression?, apple: NSRegularExpression?,
                                   processor: NSRegularExpression?, slashed: NSRegularExpression?, reference: NSRegularExpression?,
                                   trailing: NSRegularExpression?, domain: NSRegularExpression?, number: NSRegularExpression?) = (
        try? NSRegularExpression(pattern: #"(?<=\S)\s+\S*(?:…|\.\.\.)$"#),
        try? NSRegularExpression(pattern: #"^GOOGLE\s*\*\s*"#, options: .caseInsensitive),
        try? NSRegularExpression(pattern: #"^APL\s*\*\s*"#, options: .caseInsensitive),
        try? NSRegularExpression(pattern: #"^(?:PAYPAL|SQ|SP|TST|STRIPE|PP)\s*\*\s*"#, options: .caseInsensitive),
        try? NSRegularExpression(pattern: #"/(?:BILL|US|UK|CA|EU)\b"#, options: .caseInsensitive),
        try? NSRegularExpression(pattern: #"\s*\*[A-Za-z0-9]{4,}\b"#),
        try? NSRegularExpression(pattern: #"\s+(?:USA|US|UK|CA|EU|IE|INC\.?|LLC|LTD\.?|CORP\.?|GMBH|B\.V\.?|S\.A\.?|AB|PTY|PLC|BILLING|RECURRING|AUTOPAY)$"#,
                                 options: .caseInsensitive),
        try? NSRegularExpression(pattern: #"(?:\.(?:com|io|tv|app|co|org|net|de|fr|es|uk|ca)|\s+com)$"#, options: .caseInsensitive),
        try? NSRegularExpression(pattern: #"(?<=\S)\s+(?:#?\d{4,}|(?=[A-Za-z]*\d)(?=\d*[A-Za-z])[A-Za-z0-9]{5,})$"#))

    private static func removing(_ regex: NSRegularExpression?, from text: String) -> String {
        regex?.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "") ?? text
    }

    static func cleanCandidateServiceName(_ raw: String) -> (name: String, paymentMethod: String?)? {
        // The "(" of an amount in brackets, money out as an accountant writes it ("COSTCO WHSE #0482 ($212.47)"), is the amount's.
        var name = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "(")))
        // A word the screen cut off ("BELL MOBILITY  PRE-AU…") is not a word of the name.
        name = removing(nameTrims.cutOff, from: name)
        // The mark of an estimate before an amount ("Arcadia  ~$59.03") is the amount's, never the name's (R17).
        name = name.replacingOccurrences(of: #"\s*[~≈]\s*$"#, with: "", options: .regularExpression)
        var paymentMethod: String?

        let upper = name.uppercased()
        if upper.hasPrefix("GOOGLE *") || upper.hasPrefix("GOOGLE*") {
            paymentMethod = "Google Play"
            name = removing(nameTrims.google, from: name)
        } else if upper.hasPrefix("APL*") || upper.contains("APPLE.COM/BILL") {
            paymentMethod = "Apple"
            name = removing(nameTrims.apple, from: name)
        } else {
            name = removing(nameTrims.processor, from: name)
        }

        name = removing(nameTrims.slashed, from: name)
        name = removing(nameTrims.reference, from: name)
        name = removing(nameTrims.trailing, from: name)
        name = removing(nameTrims.domain, from: name)
        for _ in 0..<2 { name = removing(nameTrims.number, from: name) }
        name = withPossessives(withoutLegalForm(name))
        name = name.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ">›•·-–—−")))
        guard name.count >= 2, name.count <= 48 else { return nil }
        guard name.contains(where: \.isLetter) else { return nil }
        if name == name.uppercased(), name.count > 4 {
            name = titleCased(name)
        }
        return (name, paymentMethod)
    }

    static func isPlanSubtitle(_ text: String,
                               forService serviceName: String,
                               nextLine: VisualLine?,
                               defaultCurrency: String,
                               inSubscriptionList: Bool,
                               cardAlreadyHasPrice: Bool = false,
                               now: Date,
                               calendar: Calendar,
                               catalog: MerchantCatalog) -> Bool {
        if let cleaned = cleanCandidateServiceName(text) {
            let resolved = resolveService(cleaned.name, catalog: catalog)
            if resolved.isKnown, !ServiceName.same(resolved.name, serviceName) { return false }
        }
        // If the open card already has a price and the next line carries a new price, this line starts a new card.
        if cardAlreadyHasPrice, let next = nextLine,
           extractPriceAndFrequency(in: next.text, defaultCurrency: defaultCurrency).price != nil {
            return false
        }
        let lower = text.lowercased()
        let planIndicators = [
            "plan", "tier", "individual", "family", "duo", "student", "personal", "standard", "basic",
            "premium", "pro", "plus", "ultra", "max", "monthly", "annual", "yearly", "gb", "tb",
            "with ads", "ad-free", "bundle", "membership", "subscription", "storage", "all-access", "all access",
            "unlimited", "forfait", "abo", "tarif", "ファミリー", "個人", "ベーシック", "عائلي", "فردي"
        ]
        if planIndicators.contains(where: { lower.contains($0) }) { return true }
        if ServiceName.same(text, serviceName) { return true }
        if !cardAlreadyHasPrice, inSubscriptionList, let next = nextLine {
            let nextLower = next.text.lowercased()
            let nextHasPrice = extractPriceAndFrequency(in: next.text, defaultCurrency: defaultCurrency).price != nil
            let nextHasDate = extractDateInfo(in: next.text, now: now, calendar: calendar).hasKeyword
            if nextHasPrice || nextHasDate || containsExpiryWord(nextLower) || containsTrialWord(nextLower) {
                return true
            }
        }
        return false
    }

    static func isPlausibleTitle(_ name: String, bankRow: Bool = false) -> Bool {
        let lower = name.lowercased()
        if startsWithDateOrBillingKeyword(lower, bankRow: bankRow) { return false }
        if name.contains("•") || name.contains(" · ") { return false }
        let months = "jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec"
        if lower.range(of: "^\\d{1,2}\\.?\\s*(\(months))\\b", options: .regularExpression) != nil { return false }
        if lower.range(of: "^(\(months))[a-z]*\\.?\\s+\\d{1,2}\\b", options: .regularExpression) != nil { return false }
        let words = name.split(whereSeparator: \.isWhitespace)
        guard (1...5).contains(words.count) else { return false }
        if name.hasSuffix(".") || name.hasSuffix("?") || name.hasSuffix("!") { return false }
        return true
    }
}
