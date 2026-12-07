import Foundation

/// The words the screenshot parser reads a row by: how often it charges, money coming in, a bank row's own
/// labels, bills, and the headers of a list whose every row repeats. Kept apart from the layout logic in
/// `ScreenshotParser.swift`.
extension ScreenshotParser {

    /// Whether `resolved` is `raw` with only a plan's name after it.
    static func addsOnlyAPlan(_ raw: String, to resolved: String) -> Bool {
        let plans: Set<String> = ["team", "plus", "pro", "premium", "family", "business", "enterprise", "individual",
                                  "duo", "student", "basic", "standard", "max", "ultra"]
        let r = raw.trimmingCharacters(in: .whitespaces).lowercased(), full = resolved.lowercased()
        guard full.count > r.count, full.hasPrefix(r + " ") else { return false }
        return plans.contains(String(full.dropFirst(r.count + 1)))
    }

    /// The words that were read, spelt as the catalog spells them: "CHATGPT" where the catalog has "ChatGPT Plus" is "ChatGPT".
    static func spelled(_ raw: String, as resolved: String) -> String {
        let read = raw.trimmingCharacters(in: .whitespaces)
        let catalogs = String(resolved.prefix(read.count))
        return catalogs.lowercased() == read.lowercased() ? catalogs : read
    }

    /// Headers of a list whose every row repeats: a bank's or card's recurring payments, standing orders.
    static let recurringListHeaders: Set<String> = [
        "recurring", "recurring payments", "recurring charges", "upcoming bills", "bills & subscriptions",
        "subscriptions & bills", "standing orders", "direct debits", "scheduled payments",
        "abos", "daueraufträge", "lastschriften", "abonnements", "prélèvements", "pagos recurrentes", "suscripciones",
        "定期支払い", "サブスクリプション", "المدفوعات المتكررة", "الاشتراكات"
    ]

    /// Explicit Apple Settings › Subscriptions markers (in all six languages).
    static let appleExplicitMarkers: Set<String> = [
        "apple account", "apple id", "share new subscriptions", "renewal receipts", "share with family",
        "edit subscription", "neue abos teilen", "verlängerungsbelege", "abo bearbeiten",
        "partager les nouveaux abonnements", "reçus de renouvellement", "modifier l'abonnement",
        "compartir suscripciones nuevas", "recibos de renovación", "editar suscripción",
        "新しいサブスクリプションを共有", "更新領収書", "サブスクリプションを編集",
        "مشاركة الاشتراكات الجديدة", "إيصالات التجديد", "تعديل الاشتراك"
    ]

    /// Markers that prove the screenshot is from a non-Apple store or a bank/card app.
    static let nonAppleSourceMarkers: [String] = [
        "google play", "play store", "paypal", "prime video channels", "amazon channels",
        "available balance", "current balance", "current account", "checking", "recent transactions",
        "transactions", "card payment", "direct debit", "standing order", "recurring payments"
    ]

    /// Lines that begin alternative plan tiers or footer actions on an Edit Subscription screen.
    static func isSingleSubscriptionScreen(_ lines: [VisualLine]) -> Bool {
        let headers: Set<String> = [
            "edit subscription", "abo bearbeiten", "modifier l'abonnement", "editar suscripción",
            "サブスクリプションを編集", "تعديل الاشتراك"
        ]
        return lines.contains { headers.contains($0.text.lowercased().trimmingCharacters(in: .whitespaces)) }
    }

    static func isEditScreenCutoff(_ lower: String) -> Bool {
        let trimmed = lower.trimmingCharacters(in: .whitespaces)
        let exact: Set<String> = [
            "see all plans", "other plans", "available plans", "options", "cancel subscription", "cancel free trial",
            "alle abos anzeigen", "abo kündigen", "voir tous les forfaits", "annuler l'abonnement",
            "ver todos los planes", "cancelar suscripción", "すべてのプランを表示", "サブスクリプションをキャンセル",
            "عرض جميع الباقات", "إلغاء الاشتراك"
        ]
        if exact.contains(trimmed) { return true }
        return trimmed.hasPrefix("if you cancel") || trimmed.hasPrefix("when you cancel")
            || trimmed.hasPrefix("wenn du kündigst") || trimmed.hasPrefix("si vous résiliez")
            || trimmed.hasPrefix("si cancelas")
    }

    /// Money coming in, never a subscription: a "+" before the amount, or a word that says so.
    static func isIncomeOrTransfer(_ lower: String, inAppleSubscriptions: Bool = false) -> Bool {
        let range = NSRange(location: 0, length: (lower as NSString).length)
        func has(_ regex: NSRegularExpression?) -> Bool { regex?.firstMatch(in: lower, range: range) != nil }
        if has(incomeSign) || has(incomeWords) || has(conversion) { return true }
        if !inAppleSubscriptions {
            if has(balanceWords) || ["残高", "利用可能額", "رصيد"].contains(where: lower.contains) { return true }
        }
        // Cash out of a machine, and paying a card's bill: money moved, nothing bought.
        if has(cashWords) || ["payment - thank you", "payment thank you", "thank you for your payment", "payment received",
                              "paiement reçu", "zahlung erhalten", "pago recibido"].contains(where: lower.contains) {
            return true
        }
        let localized = [
            "gehalt", "lohn", "überweisung", "erstattung", "gutschrift", "salaire", "virement", "remboursement",
            "nómina", "salario", "transferencia", "reembolso", "ingreso", "給与", "振込", "返金", "入金", "راتب", "تحويل", "استرداد", "إيداع"
        ]
        return localized.contains { lower.contains($0) }
    }

    /// The "+" stands on its own: in "Disney+ $159.99" it is part of a name.
    private static let incomeSign = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}])\+\s*(?:(?:[a-z]{1,3})?[€$£¥₹₺₩₽]|[a-z]{3}\s)?\s*\d"#)
    /// Whole words, so "Pinterest" does not match "interest".
    private static let incomeWords = try? NSRegularExpression(
        pattern: #"\b(?:salary|payroll|paycheck|deposit|refund|transfer|interest|cashback|reimbursement|zelle|dir dep|direct dep|ach credit)\b"#)
    /// A balance, in English and in German, French and Spanish ("Kontostand", "Solde", "Saldo disponible").
    private static let balanceWords = try? NSRegularExpression(
        pattern: #"\b(?:available\s+balance|current\s+balance|account\s+balance|total\s+balance|ending\s+balance|balance|available)\b"#
            + #"|(?<!\p{L})(?:kontostand|saldo|solde|disponible|verfügbar)(?!\p{L})"#)
    private static let cashWords = try? NSRegularExpression(
        pattern: #"(?<!\p{L})(?:atm|withdrawal|bargeldauszahlung|geldautomat|retrait|retiro|cajero)(?!\p{L})"#)

    /// A row's own label in a bank's list: how it was paid, not who was paid.
    static func isRowLabel(_ lower: String) -> Bool {
        ["card payment", "card subscription", "direct debit", "standing order", "credit transfer", "debit transfer",
         "contactless", "online payment", "pending", "recurring card payment", "lastschrift", "dauerauftrag",
         "kartenzahlung", "prélèvement", "paiement par carte", "domiciliación", "pago con tarjeta", "口座振替",
         "カード払い", "خصم مباشر"].contains { lower.hasPrefix($0) }
    }

    /// "Every 2 months" and its translations.
    static func isEveryTwoMonths(_ lower: String) -> Bool {
        ["every 2 months", "every two months", "bimonthly", "bi-monthly", "every other month", "alle 2 monate",
         "tous les 2 mois", "cada 2 meses", "2か月ごと", "2ヶ月ごと", "كل شهرين"].contains { lower.contains($0) }
    }

    /// What a card's descriptor names after its "*": the product first ("ADOBE *CREATIVE CLOUD", "OPENAI *CHATGPT"), then
    /// the merchant with it, then the merchant alone ("UBER *TRIP"), whichever the catalog knows. A reference after the "*"
    /// ("AMAZON PRIME*2K4LL8YH3") and a payment processor before it ("PAYPAL *", "SQ *") are `cleanCandidateServiceName`'s.
    static func starDescriptorName(_ text: String, catalog: MerchantCatalog) -> String? {
        guard let star = text.firstIndex(of: "*") else { return nil }
        let merchant = text[..<star].trimmingCharacters(in: .whitespaces)
        let detail = text[text.index(after: star)...].trimmingCharacters(in: .whitespaces)
        let processors: Set<String> = ["google", "apl", "paypal", "sq", "sp", "tst", "stripe", "pp"]
        guard !merchant.isEmpty, let first = detail.split(separator: " ").first, !first.contains(where: \.isNumber),
              !processors.contains(merchant.lowercased()) else { return nil }
        for candidate in [detail, merchant + " " + detail, merchant] {
            guard let cleaned = cleanCandidateServiceName(candidate) else { continue }
            let resolved = resolveService(cleaned.name, catalog: catalog)
            if resolved.isKnown { return resolved.name }
        }
        return nil
    }

    /// The most one charge on a bank's page can be: about five thousand dollars in the page's money, and never less than
    /// the flat ceilings it replaces (5,000, or 2,000,000 in a money without cents). ₹1,25,000 is a charge someone makes.
    static func largestCharge(in currency: String) -> Decimal {
        let flat: Decimal = ReceiptTextAnalyzer.wholeUnitCurrencies.contains(currency) ? 2_000_000 : 5_000
        return max(flat, CurrencyRates.fallback.convert(5_000, from: "USD", to: currency) ?? flat)  // money-guard: a ceiling for one charge, in any money
    }

    /// A descriptor naming a membership or a subscription, in the app's languages, is for one: the charge repeats.
    static let membershipWords = try? NSRegularExpression(pattern:
        #"(?i)(?<!\p{L})(?:membership|subscription|subscr|mitgliedschaft|abonnement|abo|suscripci[oó]n|membres[ií]a|adh[ée]sion|cotisation|会員|会費|月額|اشتراك|عضوية|club\s+fee|(?:member|monthly|annual)\s+(?:fee|dues)|dues|mitgliedsbeitrag|cuota)(?!\p{L})"#)

    /// Money moved from one currency into another in one account ("Converted 500.00 GBP to 627.40 USD", "Exchanged"):
    /// nothing bought.
    private static let conversion = try? NSRegularExpression(pattern:
        #"\d[\d,.]*\s?[a-z]{3}\s+(?:to|into|→|->)\s+\d[\d,.]*\s?[a-z]{3}\b|^(?:converted|exchanged)\b|\bcurrency exchange\b"#)

    /// A bare number with two decimals and a money-out mark on a bank's row ("15.99-", "-15.99", "15.99 DR"). Without a
    /// mark a bare number is not read there: it may be a balance, a store's number, or money in.
    private static let markedBareAmount = try? NSRegularExpression(pattern:
        #"(?<![\d,.])([-−])?(\d{1,3}(?:[,\x{00A0} ]\d{3})*\.\d{2}|\d{1,3}(?:[.\x{00A0} ]\d{3})*,\d{2})(?:([-−])|\s?(DR|Dr|DB)\b)?(?![\d,.])"#)

    static func markedBareAmount(in text: String, reader: String) -> PriceMatch? {
        let ns = text as NSString
        for match in markedBareAmount?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            let marked = (1...4).contains { $0 != 2 && match.range(at: $0).location != NSNotFound }
            // On a page that marks money in with "+" and leaves money out unmarked, an unmarked amount ending the row is
            // money out (R15, `PageReading.plusMarksMoneyIn`).
            let rest = ns.substring(from: match.range.location + match.range.length).trimmingCharacters(in: .whitespaces)
            // A figure followed by "%" is a share or a change, never a price ("(-92.94%)", R17).
            if rest.hasPrefix("%") { continue }
            let endsRow = rest.isEmpty
            guard marked || page.plusMarksMoneyIn && endsRow && !ns.substring(to: match.range.location).hasSuffix("+"),
                  let parsed = ReceiptTextAnalyzer.parseAmount(ns.substring(with: match.range(at: 2)), currency: reader),
                  parsed.value > 0, parsed.value < largestCharge(in: reader) else { continue }
            return PriceMatch(amount: parsed.value, currency: reader, range: match.range, earliestRange: match.range,
                              latestRange: match.range, currencyAssumed: true)
        }
        return nil
    }

    /// The shops that also sell one-off things, by their names' words ("uber", "amazon").
    private static let shopNames: [[String]] = MerchantCatalog.builtin.profiles.filter { $0.kind == .mixedCommerce }.map { runs($0.displayName) }

    /// A row that starts with a shop's name and does not hold the whole name of the service a name-key match found
    /// ("UBER EATS" is not "Uber One"): a purchase at the shop.
    static func namesAShopNotItsService(_ raw: String, service: String) -> Bool {
        let words = runs(raw), serviceWords = runs(service).filter { $0 != "+" }
        guard shopNames.contains(where: { !$0.isEmpty && words.starts(with: $0) }) else { return false }
        return !serviceWords.allSatisfy(words.contains)
    }

    /// A store's number, four digits or more, and the town after it, at the end of a descriptor ("TESCO STORES 2041 LEEDS",
    /// "WHOLEFDS MKT 10234"). Shorter numbers are a product's own ("Microsoft 365 Family").
    static let storeNumberAndTown = try? NSRegularExpression(pattern: #"(?<=\p{L})\s+(?:#\d{3,}|\d{4,})(?:\s+\p{L}[\p{L}\s.'-]*)?$"#)

    /// A figure grouped the Indian way, in twos above the thousands: "1,25,000.00", "12,34,567".
    static let indianGrouped = try? NSRegularExpression(pattern: #"(?<![\d,.])\d{1,2}(?:,\d{2})+,\d{3}(?:\.\d{1,2})?(?![\d,])"#)

    // MARK: - Money out and money in by their marks

    enum MoneyMark { case out, into, none }

    private static let markWords = try? NSRegularExpression(pattern: #"(?i)\b(?:dr|db|cr)\b"#)
    private static let bareAmountAlone = try? NSRegularExpression(pattern:
        #"^[+\-−(]?\s?(\d{1,3}(?:[,.\x{00A0} ]\d{3})*[.,]\d{2})\s?[-−)]?\s?(?:DR|Dr|DB|CR|Cr)?$"#)

    /// The figure of a run that is one bare amount and nothing else ("26.00", "+1,992.03", "15.99-"): its range, or nil.
    static func bareAmountRange(_ text: String) -> NSRange? {
        bareAmountAlone?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))?.range(at: 1)
    }

    /// The marks of a run that is one amount and nothing else ("-$15.49", "($212.47)", "₹649.00 Dr", "+£2,150.00",
    /// "$500.00"): money out (a minus before or after it, brackets, Dr, DB), money in ("+", Cr), or none. Nil for a run that
    /// is not one amount alone.
    static func moneyMark(of text: String) -> MoneyMark? {
        var figures: [(range: NSRange, Void)] = statementMoneyFigures(in: text).map { ($0.range, ()) }
        // A bare number alone ("15.99-", "1,850.00") counts too, on a page that writes no money's mark.
        if figures.isEmpty, let bare = bareAmountAlone?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
            figures = [(bare.range(at: 1), ())]
        }
        guard figures.count == 1, let figure = figures.first else { return nil }
        let rest = (text as NSString).replacingCharacters(in: figure.range, with: " ")
        let bare = replacing(markWords, in: rest).trimmingCharacters(in: CharacterSet(charactersIn: " +-−–()"))
        guard bare.isEmpty else { return nil }
        if rest.contains(where: { "-−–(".contains($0) }) || rest.range(of: #"(?i)\b(?:dr|db)\b"#, options: .regularExpression) != nil { return .out }
        if rest.contains("+") || rest.range(of: #"(?i)\bcr\b"#, options: .regularExpression) != nil { return .into }
        return MoneyMark.none
    }

    private static func replacing(_ regex: NSRegularExpression?, in text: String) -> String {
        regex?.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ") ?? text
    }

    /// A page of one amount column whose amounts mostly carry a money-out mark: there, an amount with no mark is money
    /// in (a deposit with no word saying so, beside charges in brackets) and never a row.
    static func unmarkedIsMoneyIn(_ marks: [MoneyMark?]) -> Bool {
        let marks = marks.compactMap { $0 }
        return marks.count >= 3 && marks.filter({ $0 == .out }).count * 2 >= marks.count
    }

    /// On a page that marks one way (`PageReading`), whether the row's amount is money in by its mark alone: an unmarked
    /// amount where most carry a minus (G2), or one with a minus where most carry none (a payment or a refund back to a
    /// card: "CARD AUTOPAY PYMT -$250.00" among unmarked charges).
    static func isMoneyInByMarks(_ text: String, at range: NSRange) -> Bool {
        if page.unmarkedIsMoneyIn { return isUnmarked(text, at: range) }
        guard page.minusIsMoneyIn else { return false }
        let ns = text as NSString
        let own = ns.substring(with: range), before = ns.substring(to: range.location).trimmingCharacters(in: .whitespaces)
        return own.contains(where: { "-−–(".contains($0) }) || before.hasSuffix("-") || before.hasSuffix("−") || before.hasSuffix("(")
    }

    /// Where the rows' amounts carry no mark and a few carry a minus (a third as many at most), the minus is money back
    /// (G2's mirror). A page that writes the balance under each row is read by its rows, never by this.
    static func minusIsMoneyIn(_ marks: [MoneyMark?]) -> Bool {
        let marks = marks.compactMap { $0 }
        let unmarked = marks.filter { $0 == .none }.count, minus = marks.filter { $0 == .out }.count
        return unmarked >= 3 && minus >= 1 && minus * 3 <= unmarked
    }

    /// Vision reads a capital I as a small l and back ("OpenAl" for OpenAI): the name read the other way, or nil.
    static func otherIOrL(_ text: String) -> String? {
        var characters = Array(text), changed = false
        for index in characters.indices.dropFirst() {
            if characters[index] == "l", characters[index - 1].isUppercase { characters[index] = "I"; changed = true }
            else if characters[index] == "I", characters[index - 1].isLowercase { characters[index] = "l"; changed = true }
        }
        return changed ? String(characters) : nil
    }

    /// Whether the amount at this place in a row's text has no mark of either way around it.
    static func isUnmarked(_ text: String, at range: NSRange) -> Bool {
        let ns = text as NSString
        // A mark the amount carries itself ("126.40-", "(15.99)", "15.99 DR") counts as much as one beside it.
        let own = ns.substring(with: range)
        if own.contains(where: { "-−–()+".contains($0) }) || own.range(of: #"(?i)\b(?:dr|db|cr)\b"#, options: .regularExpression) != nil { return false }
        let before = ns.substring(to: range.location).trimmingCharacters(in: .whitespaces)
        let after = ns.substring(from: range.location + range.length).trimmingCharacters(in: .whitespaces)
        return !before.hasSuffix("-") && !before.hasSuffix("−") && !before.hasSuffix("–") && !before.hasSuffix("+") && !before.hasSuffix("(")
            && after.range(of: #"(?i)^(?:[-−–)]|dr\b|db\b|cr\b)"#, options: .regularExpression) == nil
    }

    /// On a page whose marks Vision misread (`marksMisread`), one stray character glued to an amount ("S412.00",
    /// "·5,000.00") is that misread mark: the reader's own symbol stands in for it, and the amount is read.
    private static let strayMark = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\d])[^\s\d+\-−.,()\p{Sc}](?=\d{1,3}(?:[,.\x{00A0} ]?\d{2,3})*[.,]\d{2}(?!\d))"#)

    /// For money with no cents (the yen, the won): a mark in front of a whole amount ("·1,490", "·580").
    private static let strayWholeMark = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\d])[^\s\d+\-−.,()\p{Sc}](?=(?:\d{1,3}(?:,\d{3})+|\d{3,})(?![\d.,]))"#)

    static func readingStrayMarks(_ text: String, as reader: String) -> String {
        let regex = ReceiptTextAnalyzer.wholeUnitCurrencies.contains(reader) ? strayWholeMark : strayMark
        // The money's bare symbol ("¥", not "JP¥"): letters beside it would read as a name.
        let symbol = MoneyFormat.symbol(for: reader), bare = symbol.filter { !$0.isLetter }
        return regex?.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length),
                                               withTemplate: NSRegularExpression.escapedTemplate(for: bare.isEmpty ? symbol : bare)) ?? text
    }

    /// A whole run that is an amount with one mark in front of it ("$649.00 Dr", "S412.00", "·5,000.00"): the mark.
    private static let markedAmount = try? NSRegularExpression(
        pattern: #"^[+\-−]?\s?([^\s\d+\-−.,()])\s?\d{1,3}(?:[,.\x{00A0} ]?\d{2,3})*[.,]\d{2}(?:\s?(?:Dr|Cr|DR|CR))?$"#)
    private static let markedWholeAmount = try? NSRegularExpression(pattern: #"^[+\-−]?\s?([^\s\d+\-−.,()#№])(?:\d{1,3}(?:,\d{3})+|\d{3,})$"#)

    /// Vision gives one page's amounts one money's mark. When the marks in front of a page's amounts disagree, none of them
    /// on more than half, and some are no money's mark at all, Vision could not read the symbol (one rupee sign after
    /// another came back as "$", "S", "₴" and "·" on one page): the amounts are the reader's money, and assumed. A single
    /// misread on a page of one mark ("S5.25" among "$" rows) changes nothing.
    /// The same mark, no money's, on every one of three amounts or more ("·1,490", "·580", "·980" where the screen shows "¥"):
    /// Vision read the money's symbol as that mark every time. For money with no cents, whole amounts count.
    static func marksMisread(_ texts: [String], reader: String) -> Bool {
        let whole = ReceiptTextAnalyzer.wholeUnitCurrencies.contains(reader)
        let marks: [Character] = texts.compactMap { text in
            let ns = text as NSString, range = NSRange(location: 0, length: ns.length)
            guard let match = markedAmount?.firstMatch(in: text, range: range)
                    ?? (whole ? markedWholeAmount?.firstMatch(in: text, range: range) : nil) else { return nil }
            return ns.substring(with: match.range(at: 1)).first
        }
        guard marks.count >= 3 else { return false }
        let isMoney: (Character) -> Bool = { $0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .currencySymbol } }  // money-guard: tells a money mark from a misread one on a screenshot
        let notMoney = marks.contains { !isMoney($0) }
        let mostOfOne = Dictionary(grouping: marks, by: { $0 }).values.map(\.count).max() ?? 0
        let oneMisreadMark = Set(marks).count == 1 && !isMoney(marks[0])
        return notMoney && (mostOfOne * 2 <= marks.count || oneMisreadMark)
    }

    /// Whether a page's rows carry a UK statement's payment codes in front of their names ("DD NETFLIX.COM",
    /// "02/11/2026 SO MR A LANDLORD"): only then is "BP" a bill payment and not the petrol brand.
    static func carriesPaymentCodes(_ lines: [String], now: Date, calendar: Calendar) -> Bool {
        lines.contains { line in
            let text = stripLeadingDate(from: line, now: now, calendar: calendar).remainder
            return text.range(of: #"^(?:DDR?|S/?O|STO|FPO|DEB|VIS|TFR)\s"#, options: .regularExpression) != nil
        }
    }

    /// A descriptor's last word saying the charge repeats ("OPENAI *CHATGPT SUBSCR", "NYTIMES DIGITAL SUBSCRIPTION"): it
    /// comes off the name, and the row repeats.
    static func strippingRepeatWord(_ text: String) -> (text: String, repeats: Bool) {
        guard let word = text.range(of: #"(?<=\S)\s+(?:subscr|subscription|recurring|autopay)\.?$"#,
                                    options: [.regularExpression, .caseInsensitive]) else { return (text, false) }
        return (String(text[..<word.lowerBound]), true)
    }

    /// Rent, insurance, energy and the like: recurring, but a bill rather than a subscription. "Gas" is the utility only
    /// on a row that repeats (a direct debit, a biller); on a card's one charge it is a filling station.
    static func isBill(_ name: String, repeats: Bool = true) -> Bool {
        let lower = name.lowercased()
        let words = Set(lower.split { !$0.isLetter }.map(String.init))
        let bills: Set<String> = ["rent", "insurance", "electric", "electricity", "energy", "water", "mortgage", "loan",
                                  "utility", "utilities", "hydro", "council", "miete", "versicherung", "strom", "loyer",
                                  "assurance", "électricité", "alquiler", "seguro", "luz", "facture", "factura", "家賃", "保険",
                                  // R19: a tax, or a payment to the government: never a subscription.
                                  "tax", "taxes", "impuesto", "impuestos", "gobierno", "hacienda", "steuer", "steuern", "finanzamt",
                                  "impôt", "impôts", "税金", "ضريبة"]
        if !words.isDisjoint(with: bills) || (repeats && words.contains("gas")) { return true }
        // German and Japanese compound nouns ("Hausratversicherung", "Kaltmiete", "生命保険", "家賃振込").
        let compoundRoots = ["versicherung", "miete", "strom", "steuer", "家賃", "保険"]
        return compoundRoots.contains { lower.contains($0) }
    }

    /// "Every 4 weeks" and its translations.
    static func isEveryFourWeeks(_ lower: String) -> Bool {
        ["every 4 weeks", "every four weeks", "4-weekly", "four-weekly", "/4wk", "alle 4 wochen", "toutes les 4 semaines",
         "cada 4 semanas", "4週間ごと", "كل 4 أسابيع"].contains { lower.contains($0) }
    }

    private static let trialDurationStripRegex = try? NSRegularExpression(
        pattern: #"(?i)(?:\b(?:free\s+(?:for\s+)?)?\d+\s*[-]?\s*(?:days?|weeks?|wks?|months?|mos?|years?|yrs?)\s+free\b|\bfree\s+for\s+\d+\s*(?:days?|weeks?|months?|years?)\b|\b(?:free\s+)?trial\s*[:\-–]\s*\d+\s*(?:days?|weeks?|wks?|months?|mos?|years?|yrs?)\b|\b\d+\s*(?:mois\s+offerts?|monate\s+kostenlos|meses\s+gratis)\b|\d+\s*(?:か月|ヶ月|週間|日間)\s*無料)"#
    )

    static func extractFrequency(in rawLower: String) -> BillingFrequency? {
        if isEveryFourWeeks(rawLower) || isEveryTwoMonths(rawLower) { return nil }
        // Strip trial-length phrases ("3 months free", "1 month free") so a free-trial banner never
        // sets the paid billing frequency to quarterly or monthly.
        let stripped = trialDurationStripRegex.map {
            $0.stringByReplacingMatches(in: rawLower, range: NSRange(location: 0, length: (rawLower as NSString).length), withTemplate: " ")
        } ?? rawLower
        // Normalize OCR spaces around slashes ("$19.99 / month" -> "$19.99/month").
        let lower = stripped.replacingOccurrences(of: #"\s*/\s*"#, with: "/", options: .regularExpression)

        // Check biweekly BEFORE weekly ("biweekly" contains "weekly").
        if lower.range(of: #"/2wk(?![a-z])"#, options: .regularExpression) != nil
            || lower.contains("/2 weeks") || lower.contains("every 2 weeks")
            || lower.contains("biweekly") || lower.contains("bi-weekly") || lower.contains("fortnightly")
            || lower.contains("alle 2 wochen") || lower.contains("toutes les 2 semaines")
            || lower.contains("cada 2 semanas") || lower.contains("2週間") || lower.contains("كل أسبوعين")
            || lower.contains("/2주") || lower.contains("2주마다") {
            return .biweekly
        }
        if lower.range(of: #"/(?:wk|week|w)(?![a-z])"#, options: .regularExpression) != nil
            || lower.contains("per week") || lower.contains("weekly")
            || lower.contains("every week") || lower.contains("a week")
            || lower.contains("/woche") || lower.contains("pro woche") || lower.contains("wöchentlich")
            || lower.contains("/semaine") || lower.contains("par semaine") || lower.contains("hebdomadaire")
            || lower.contains("/semana") || lower.contains("semanal") || lower.contains("cada semana")
            || lower.contains("/週") || lower.contains("週額") || lower.contains("毎週")
            || lower.contains("/أسبوع") || lower.contains("أسبوعي") || lower.contains("في الأسبوع")
            || lower.contains("/주") || lower.contains("매주") {
            return .weekly
        }
        if lower.range(of: #"/3mo(?![a-z])"#, options: .regularExpression) != nil
            || lower.contains("/3 months") || lower.contains("every 3 months")
            || lower.contains("quarterly") || lower.contains("3 months") || lower.contains("every quarter")
            || lower.contains("vierteljährlich") || lower.contains("alle 3 monate") || lower.contains("quartalsweise")
            || lower.contains("trimestriel") || lower.contains("tous les 3 mois")
            || lower.contains("trimestral") || lower.contains("cada 3 meses")
            || lower.contains("3か月") || lower.contains("3ヶ月") || lower.contains("四半期")
            || lower.contains("ربع سنوي") || lower.contains("كل 3 أشهر")
            || lower.range(of: #"(?<!\d)3\s?개월"#, options: .regularExpression) != nil || lower.contains("분기") {
            return .quarterly
        }
        // Check semiannual BEFORE yearly ("semi-annual" and "biannual" contain "annual").
        if lower.range(of: #"/6mo(?![a-z])"#, options: .regularExpression) != nil
            || lower.contains("/6 months") || lower.contains("every 6 months")
            || lower.contains("semiannual") || lower.contains("semi-annual") || lower.contains("biannual")
            || lower.contains("bi-annual") || lower.contains("6 months")
            || lower.contains("halbjährlich") || lower.contains("alle 6 monate")
            || lower.contains("semestriel") || lower.contains("tous les 6 mois")
            || lower.contains("semestral") || lower.contains("cada 6 meses")
            || lower.contains("6か月") || lower.contains("6ヶ月") || lower.contains("半年")
            || lower.contains("نصف سنوي") || lower.contains("كل 6 أشهر")
            || lower.range(of: #"(?<!\d)6\s?개월"#, options: .regularExpression) != nil {
            return .semiannual
        }
        if lower.range(of: #"/(?:yr|year|y|jahr|an|année|año)(?![a-zà-ÿ])"#, options: .regularExpression) != nil
            || lower.contains("/1 year") || lower.contains("per year")
            || lower.contains("per yr") || lower.contains("yearly") || lower.contains("every year")
            || lower.contains("every 12 months") || lower.contains("per annum") || lower.contains("a year")
            || lower.contains("annual") || lower.contains("1 year")
            || lower.contains("pro jahr") || lower.contains("jährlich")
            || lower.contains("par an") || lower.contains("annuel")
            || lower.contains("al año") || lower.contains("por año") || lower.contains("cada año") || lower.contains("anual")
            || lower.contains("/年") || lower.contains("年額") || lower.contains("年間") || lower.contains("毎年")
            || lower.contains("/سنة") || lower.contains("في السنة") || lower.contains("سنوي")
            || lower.contains("/년") || lower.contains("매년") || lower.contains("연간") || lower.range(of: #"(?<!\d)1\s?년"#, options: .regularExpression) != nil {
            return .yearly
        }
        if lower.range(of: #"/(?:mo|month|m|monat|mois|mes)(?![a-zà-ÿ])"#, options: .regularExpression) != nil
            || lower.contains("per month") || lower.contains("monthly")
            || lower.contains("every month") || lower.contains("a month") || lower.contains("1 month")
            || lower.contains("pro monat") || lower.contains("monatlich")
            || lower.contains("par mois") || lower.contains("mensuel")
            || lower.contains("al mes") || lower.contains("por mes") || lower.contains("cada mes") || lower.contains("mensual")
            || lower.contains("/月") || lower.contains("月額") || lower.contains("毎月") || lower.contains("1か月") || lower.contains("1ヶ月")
            || lower.contains("/شهر") || lower.contains("في الشهر") || lower.contains("شهري")
            || lower.contains("/월") || lower.contains("매월") || lower.contains("매달") || lower.contains("월간") || lower.range(of: #"(?<!\d)1\s?개월"#, options: .regularExpression) != nil {
            return .monthly
        }
        return nil
    }

    static func isActiveHeader(_ lower: String) -> Bool {
        // "활성화된 구독" and "만료된 구독" are the words of Apple's Korean iPhone guide for the two groups (2026-12-06).
        ["active", "active subscriptions", "actifs", "aktiv", "activas", "有効", "نشطة", "활성", "활성 구독", "활성화된 구독"]
            .contains(lower.trimmingCharacters(in: .whitespaces))
    }

    static func isInactiveHeader(_ lower: String) -> Bool {
        ["inactive", "expired", "inactive subscriptions", "cancelled", "canceled", "ended", "ended subscriptions", "beendet", "terminés",
         "finalizadas", "終了",
         "inactifs", "inaktiv", "abgelaufen", "gekündigt", "inactivas", "期限切れ", "منتهية", "غير نشطة", "ملغاة",
         "만료됨", "만료된 구독", "비활성", "해지됨"]
            .contains(lower.trimmingCharacters(in: .whitespaces))
    }

    static func containsPastExpiryWord(_ lower: String) -> Bool {
        let localized = [
            "abgelaufen", "gekündigt", "beendet", "expiré", "résilié", "annulé",
            "venció", "caducó", "caducada", "expiró", "cancelada", "cancelado",
            "期限切れ", "解約済み", "キャンセル済み", "منتهي", "ملغى", "ملغاة"
        ]
        if localized.contains(where: { lower.contains($0) }) { return true }
        return lower.range(of: #"\b(?:expired|cancelled|canceled|ended)\b"#, options: .regularExpression) != nil
    }

    static func containsExpiryWord(_ lower: String) -> Bool {
        if containsPastExpiryWord(lower) { return true }
        return lower.range(of: #"\bexpires\b"#, options: .regularExpression) != nil
    }

    static func containsTrialWord(_ lower: String) -> Bool {
        ["free trial", "trial ends", "trial expires", "offer expires", "free period expires", "free period ends",
         "essai gratuit", "l'essai expire", "essai expire", "kostenlose testphase", "gratiszeitraum", "testphase läuft ab",
         "prueba gratis", "prueba gratuita", "prueba vence", "無料トライアル", "無料体験",
         "تجربة مجانية", "فترة تجريبية", "تنتهي التجربة", "ينتهي العرض"]
            .contains { lower.contains($0) }
    }

    /// `bankRow`: a bank's descriptor, whose amount stands in its own column, so a word that opens an offer's price line
    /// ("Now $15.49") opens a name there ("NOW TV MEMBERSHIP"); alone it is still no name.
    static func startsWithDateOrBillingKeyword(_ lower: String, bankRow: Bool = false) -> Bool {
        let trimmed = lower.trimmingCharacters(in: .whitespacesAndNewlines)
        let exactPromo: Set<String> = [
            "was", "now", "save", "only", "just", "then", "from", "regular", "promo", "intro", "instead"
        ]
        if exactPromo.contains(trimmed) { return true }
        let promoOpenings = ["then ", "was ", "now ", "save ", "only ", "just ", "starting ", "intro ", "after ", "afterwards", "from ", "per "]
        if bankRow, promoOpenings.contains(where: { trimmed.hasPrefix($0) }) { return false }
        let prefixes = ["renews", "renew", "expires", "expired", "trial", "free trial", "total", "subtotal", "tax",
                        "next ", "billed ", "charged ", "due ", "upcoming", "monthly total", "yearly total",
                        "estimated total", "upcoming total", "total spent",
                        // "Then $13.99 per month" / "Was $22.99 Now $15.49" are price lines, not service names.
                        "then ", "was ", "now ", "save ", "only ", "just ", "starting ", "intro ",
                        "after ", "afterwards", "from ", "per ", "renewal price", "regular price", "new price",
                        "danach", "ensuite", "después", "その後", "ثم",
                        "verlängert", "se renouvelle", "se renueva", "يتجدد"]
        return prefixes.contains { trimmed.hasPrefix($0) }
    }

    static func isChromeNoise(_ raw: String, lower: String) -> Bool {
        let trimmed = lower.trimmingCharacters(in: .whitespaces)
        // Time in iOS status bar ("9:41", "10:25 AM")
        if raw.range(of: #"^\d{1,2}:\d{2}(?:\s?[AP]M)?$"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        // Battery % or carrier indicator
        if raw.range(of: #"^\d{1,3}%$"#, options: .regularExpression) != nil { return true }
        if ["5g", "4g", "lte", "wi-fi", "wifi", "sos", "carrier"].contains(trimmed) { return true }
        if recurringListHeaders.contains(trimmed) || appleExplicitMarkers.contains(trimmed) { return true }
        let chrome: Set<String> = [
            "subscriptions", "my subscriptions", "manage subscriptions", "apple subscriptions",
            "settings", "back", "done", "edit", "search", "cancel", "cancel subscription", "cancel free trial",
            "see all plans", "other plans", "available plans", "change plan", "manage subscription", "options",
            "resubscribe", "billing history", "payment method", "about subscriptions and privacy",
            "transactions", "recent transactions", "all transactions", "current account", "checking", "savings",
            "statement", "account summary", "monthly total", "yearly total", "upcoming total",
            "manage", "see all", "view all", "filter", "sort", "today", "yesterday", "this month", "next month",
            "einstellungen", "réglages", "configuración", "設定", "الإعدادات"
        ]
        if chrome.contains(trimmed) { return true }
        if trimmed.hasPrefix("a receipt will be sent") || trimmed.hasPrefix("subscriptions you share")
            || trimmed.hasPrefix("automatically share") || trimmed.hasPrefix("if you cancel") { return true }
        return false
    }
}
