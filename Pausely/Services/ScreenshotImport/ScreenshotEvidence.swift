import CoreGraphics
import Foundation

/// R15 (2026-11-29), from the first real bank pictures: a row is shown only where the page shows a list of charges, or a list
/// of subscriptions, and only when it reads as a row. A charge left out costs the person nothing; a balance, a pot, a budget
/// line, a caption or a sentence shown as a row makes the importer look broken.
extension ScreenshotParser {

    // MARK: - E1 Evidence on the row, or in its group

    /// R16 (a), (d): the rows of a bank's page or statement that stand. A row with no price stands only on a list of
    /// subscriptions (`subscriptions`, or a renewal's words on the page). A name the catalog does not know stands only with
    /// evidence on the row itself (`own`: its own day, or the day of the header right over it, a time, a mark of money out,
    /// how often it comes), in its group (`groups`: a list's heading or a day's header over two priced rows or more), on a
    /// statement, or on a page that is nothing but rows. An account's overview, a budget, a chart, savings goals or a
    /// marketing page gives none of these: there only a service the catalog knows, with its own price, is a row.
    /// R17: on a list of bills or recurring charges (`isBillsList`) every priced row is kept, and a row with no price is kept
    /// when it has its own day and a name with no figure in it (or a known service's).
    static func withEvidence(_ items: [DetectedItem], lines: [VisualLine], subscriptions: Bool, bills: Bool = false, statement: Bool,
                             own: Set<String>, groups: [[String]], catalog: MerchantCatalog) -> [DetectedItem] {
        let listOfSubscriptions = subscriptions || lines.contains { namesARenewal($0.text) }
        let grouped = Set(groups.filter { $0.count >= 2 }.joined())
        let crop = !statement && isCropOfRows(lines)
        return items.filter { item in
            guard item.amount != nil else {
                if listOfSubscriptions { return true }
                guard bills, own.contains(item.id) else { return false }
                return !item.name.contains(where: \.isNumber) || resolveService(item.name, catalog: catalog).isKnown
            }
            if statement || crop || bills || listOfSubscriptions || own.contains(item.id) || grouped.contains(item.id) { return true }
            let known = resolveService(item.name, catalog: catalog)
            return known.isKnown && known.isSubscription
        }
    }

    /// Days in an order no list keeps: rising somewhere and falling somewhere.
    static func isImpossibleOrder(_ days: [Date]) -> Bool {
        let pairs = zip(days, days.dropFirst())
        return pairs.contains { $0 < $1 } && pairs.contains { $0 > $1 }
    }

    /// A crop of a list and nothing else: every line a row (words, then one amount at its end) or a line tight under one. A
    /// page with anything more (a title, a balance on its own, a caption, the phone's clock) is read by its other signs.
    static func isCropOfRows(_ lines: [VisualLine]) -> Bool {
        var rows = 0, previous: VisualLine?
        for line in lines {
            let runs = line.parts.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            let figures = runs.map { statementMoneyFigures(in: $0.text).count }
            if figures.reduce(0, +) == 0 {
                guard let above = previous, above.minY - line.maxY <= max(above.height, line.height) * 1.5 else { return false }
            } else {
                let wordsBefore = runs.dropLast().contains { $0.text.filter(\.isLetter).count >= 3 }
                let last = runs.last?.text ?? ""
                let ownWords = statementMoneyFigures(in: last).first.map {
                    (last as NSString).substring(to: $0.range.location).filter(\.isLetter).count >= 3
                } ?? false
                guard figures.reduce(0, +) == 1, (figures.last ?? 0) == 1, wordsBefore || ownWords else { return false }
                rows += 1
            }
            previous = line
        }
        return rows >= 1
    }

    // MARK: - E2 A sentence is never a row

    /// Words a sentence puts before an amount ("You've spent $844", "you'll save $200", "out of $5,400", "sitting on $20,000"),
    /// and words it puts after one ("$2,272 left", "$268 under", "$20,000 of"), in the languages written with spaces.
    private static let sentenceBefore: Set<String> = [
        "of", "on", "spent", "spend", "spending", "save", "saved", "saving", "earned", "earn", "about", "around", "than", "least",
        "ausgegeben", "gespart", "dépensé", "économisé", "gastado", "ahorrado", "ahorra",
        // R19: an offer's verb before its amount ("Get $30"): a promotion, never a charge.
        "get", "claim", "win", "unlock", "receive", "gagnez", "obtenez", "recevez", "erhalte", "erhalten", "sichere", "gana",
        "obtén", "consigue", "recibe",
    ]
    private static let sentenceAfter: Set<String> = [
        "left", "under", "over", "budgeted", "remaining", "saved", "spent", "earned", "of", "on", "at", "in", "for", "to", "with",
        "from", "paid", "übrig", "ausgegeben", "gespart", "restant", "reste", "dépensé", "restante", "quedan", "gastado",
    ]

    /// A money mark or an amount with its cents somewhere in the text (dollar, euro, pound, yen, rupee, won by code point).
    private static let moneyHint = try? NSRegularExpression(pattern: #"[\x{0024}\x{20AC}\x{00A3}\x{00A5}\x{20B9}\x{20A9}]|\d[.,]\d{2}(?!\d)"#)
    private static let sentenceWordBeforeFigure = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:of|on|spent|spend|spending|save|saved|saving|earned|earn|about|around|than|least|ausgegeben|gespart|dépensé|économisé|gastado|ahorrado|ahorra|"#
        // R19: an offer's verb before its amount ("Get $30", "Claim £20", "Gagnez 10 €"): a promotion, never a charge.
        + #"get|claim|win|unlock|receive|gagnez|obtenez|recevez|erhalte|erhalten|sichere|gana|obtén|consigue|recibe)\s+\S?\d"#)

    /// A run that carries its amount inside running words: a sentence of a summary, an insight or a notification ("You've spent
    /// $844 on ride share", "£18 spent at Sunglass Hut", "$2,272 left"). How often ("$78 per month") and a currency's code are
    /// not words of a sentence; what follows them is.
    static func isSentence(_ text: String) -> Bool {
        guard text.contains(where: \.isNumber), text.filter(\.isLetter).count >= 3 else { return false }
        // Cheap first: words after the last figure, or a sentence's word right before a figure. Most rows have neither.
        let lower = text.lowercased()
        let range = NSRange(location: 0, length: (lower as NSString).length)
        guard moneyHint?.firstMatch(in: lower, range: range) != nil else { return false }
        let tail = lower.reversed().prefix { !$0.isNumber }.filter(\.isLetter)
        guard tail.count >= 2 || sentenceWordBeforeFigure?.firstMatch(in: lower, range: range) != nil else { return false }
        let figures = statementMoneyFigures(in: text)
        guard let figure = figures.first else { return false }
        let ns = text as NSString
        let before = ns.substring(to: figure.range.location).lowercased()
        var after = ns.substring(from: figure.range.location + figure.range.length).lowercased()
        after = after.replacingOccurrences(of: #"^\s*(?:/\s?(?:mo|month|yr|year|wk|week)\b|(?:per|a|each|every)\s+(?:month|year|week)\b|monthly|yearly)"#,
                                           with: " ", options: .regularExpression)
        let wordsBefore = before.split { !$0.isLetter && $0 != "'" && $0 != "’" }.map(String.init)
        let wordsAfter = after.split { !$0.isLetter && $0 != "'" && $0 != "’" }.map(String.init)
            .filter { !currencyCodes.contains($0.uppercased()) && !["dr", "cr", "db"].contains($0) }
        if let last = wordsBefore.last, sentenceBefore.contains(last) { return true }
        if let first = wordsAfter.first, sentenceAfter.contains(first) { return true }
        return wordsAfter.filter { $0.count >= 2 }.count >= 2
    }

    // MARK: - E3 A look-alike currency mark

    /// Vision reads "£" as "€" (and back) on pictures that show both. When the reader's own mark is on the page, an amount in the
    /// look-alike is the reader's money, unless it sits beside or right under an amount in the reader's own mark (a home
    /// amount with the foreign amount it was, "-£10.40" over "€12.00"): there both are as written.
    static func withLookAlikeMarks(_ observations: [TextObservation], reader: String) -> [TextObservation] {
        let observations = withYenSignRead(observations, reader: reader)
        // The pound and the euro, by their code points.
        let (pound, euro) = (Character("\u{00A3}"), Character("\u{20AC}"))
        let pairs: [String: (own: Character, lookAlike: Character)] = ["GBP": (pound, euro), "EUR": (euro, pound)]
        guard let pair = pairs[MoneyFormat.normalizedCode(reader)] else { return observations }
        let hasFigure = { (run: TextObservation, mark: Character) in
            run.text.contains(mark) && run.text.contains(where: \.isNumber) && !statementMoneyFigures(in: run.text).isEmpty
        }
        let own = observations.filter { hasFigure($0, pair.own) }
        guard !own.isEmpty, observations.contains(where: { hasFigure($0, pair.lookAlike) }) else { return observations }
        return observations.map { run in
            guard hasFigure(run, pair.lookAlike), !run.text.contains(pair.own) else { return run }
            let box = run.boundingBox
            let paired = own.contains { home in
                let h = home.boundingBox
                let beside = abs(h.midY - box.midY) < max(h.height, box.height) * 0.6
                let under = h.minY - box.maxY >= -box.height * 0.3 && h.minY - box.maxY < h.height * 1.2
                    && min(h.maxX, box.maxX) - max(h.minX, box.minX) > 0
                return beside || under
            }
            guard !paired else { return run }
            return TextObservation(text: run.text.replacingOccurrences(of: String(pair.lookAlike), with: String(pair.own)),
                                   boundingBox: run.boundingBox)
        }
    }

    /// R21 (2026-12-01): the iPhone's own reader gives the yen sign back as one letter, the shapes it makes of it ("-980H",
    /// "-600F", "1,490F", "648Ґ"), where the simulator reads it whole. For a yen reader only, a run that is just a signed,
    /// grouped or three-digit number and one of those letters is an amount in yen. Never "P" (a shop's points, "100P"), never
    /// a longer word after the number, never for any other reader.
    static func withYenSignRead(_ observations: [TextObservation], reader: String) -> [TextObservation] {
        guard MoneyFormat.normalizedCode(reader) == "JPY" else { return observations }
        return observations.map { run in
            let ns = run.text as NSString
            guard let match = yenAsALetter?.firstMatch(in: run.text, range: NSRange(location: 0, length: ns.length)) else { return run }
            let number = ns.substring(with: match.range(at: 1))
            guard number.first.map({ "+-−".contains($0) }) == true || number.contains(",") || number.filter(\.isNumber).count >= 3
            else { return run }
            return TextObservation(text: number + " JPY", boundingBox: run.boundingBox)
        }
    }

    private static let yenAsALetter = try? NSRegularExpression(pattern: #"^\s*([+\-−]?\d[\d,.]*)\s?[HFГҐ]\s*$"#)

    // MARK: - E4 A name looks like a name

    /// Words that are never a name alone: a function word, a fragment of a day or a month, a hint's label.
    private static let notNames: Set<String> = [
        "of", "on", "at", "in", "to", "the", "a", "an", "and", "or", "for", "from", "with", "by", "il", "la", "le", "les", "el",
        "los", "las", "de", "du", "des", "und", "der", "die", "das", "von", "mit", "min", "day", "today", "yesterday",
        "tomorrow", "you", "your", "left", "under", "over", "total", "spent", "earned",
        // R16 (c): a row's direction or state, which a bank prints beside its day ("14.09.26 • Ausgang"), never its name.
        "out", "incoming", "outgoing", "pending", "completed", "complete", "posted", "cleared", "declined", "upcoming", "due",
        "payment", "payments", "card", "debit", "credit", "transfer", "money", "eingang", "ausgang", "ausstehend", "vorgemerkt",
        "gebucht", "karte", "belastung", "gutschrift", "entrée", "sortie", "attente", "carte", "débit", "crédit", "virement",
        "entrada", "salida", "pendiente", "tarjeta", "débito", "crédito", "入金", "出金", "保留", "カード", "支払い",
        "وارد", "صادر", "معلقة", "بطاقة", "دفعة",
    ]

    /// R16 (d): an account, a product, a pot, a budget or a category, never a merchant: a row named by these words alone is
    /// the page's own furniture ("Girokonto", "Repayments  Upfront costs", "Cash Flow", "食費").
    private static let notMerchants: Set<String> = [
        "account", "accounts", "checking", "current", "savings", "saver", "savers", "pot", "pots", "space", "spaces", "vault",
        "goal", "goals", "balance", "available", "loan", "loans", "mortgage", "repayment", "repayments", "upfront", "costs",
        "cost", "budget", "budgets", "income", "expenses", "spending", "cash", "flow", "insights", "rewards", "points", "limit",
        "statement", "portfolio", "investments", "investing", "net", "worth", "groceries", "dining", "essentials", "healthcare",
        "utilities", "housing", "konto", "girokonto", "tagesgeldkonto", "sparkonto", "depot", "kontostand", "kredit", "ausgaben",
        "einnahmen", "compte", "comptes", "solde", "épargne", "livret", "prêt", "dépenses", "revenus", "cuenta", "cuentas",
        "saldo", "ahorro", "préstamo", "gastos", "ingresos", "fondos", "pensiones", "残高", "口座", "収入", "支出", "収支", "食費",
        "住宅", "日用品", "ポイント", "رصيد", "حساب", "دخل", "مصروفات",
        // R20: a credit product or a loan, its limit or its balance ("Línea de crédito", "Personal Finance"): never a payee.
        "finance", "financing", "loan", "loans", "credit", "line", "overdraft", "mortgage", "darlehen", "kredit", "dispo",
        "dispokredit", "prêt", "crédit", "découvert", "préstamo", "crédito", "línea", "hipoteca", "ローン", "融資", "قرض", "تمويل",
        // R19: a budget's line for bills ("Bills  -$1,385"): the kind of a list, never a payee.
        "bills", "bill", "utilities", "rechnungen", "factures", "facturas",
        // R17: a spending category, as a budget or a month's breakdown names its total ("Achats & shopping", "Food / Drink").
        "shopping", "food", "drink", "drinks", "restaurants", "transport", "transportation", "travel", "entertainment", "health",
        "personal", "care", "education", "miscellaneous", "achats", "courses", "alimentation", "restauration", "loisirs", "santé",
        "logement", "transports", "einkäufe", "lebensmittel", "freizeit", "gesundheit", "wohnen", "verkehr", "compras",
        "alimentación", "comida", "restaurantes", "ocio", "salud", "vivienda", "transporte", "交通費", "娯楽", "医療", "衣服", "美容",
        "趣味", "تسوق", "طعام", "مطاعم", "مواصلات", "ترفيه", "صحة",
    ]

    /// R19 (c): how often and how much, in the app's languages: words of a budget's or a plan's line, never a merchant's.
    private static let howOftenOrMuch: Set<String> = [
        "per", "par", "pro", "por", "al", "a", "an", "each", "every", "month", "months", "monthly", "mo", "year", "years", "yearly",
        "yr", "annual", "annually", "week", "weeks", "weekly", "daily", "mois", "mensuel", "mensuelle", "annuel", "annuelle",
        "hebdomadaire", "monat", "monate", "monatlich", "jahr", "jährlich", "woche", "wöchentlich", "mes", "meses", "mensual",
        "año", "anual", "semana", "semanal", "毎月", "月額", "年額", "毎年", "毎週", "شهري", "سنوي", "أسبوعي", "شهريا",
        "left", "remaining", "planned", "spend", "spent", "spending", "overspent", "underspent", "budget", "budgeted",
        "average", "available", "restant", "reste", "dépensé", "dépenses", "prévu", "budgété", "übrig",
        "verbleibend", "geplant", "ausgegeben", "ausgaben", "restante", "gastado", "gastos", "previsto", "presupuesto", "残り",
        "予算", "支出", "متبقي", "مخطط", "other", "others", "autres", "sonstige", "sonstiges", "otros", "otras", "その他", "أخرى",
        "this", "next", "last", "ce", "cette", "diesen", "dieser", "este", "esta",
    ]

    /// The words a broken caption ends in: articles and prepositions (a name never does).
    private static let danglingWords: Set<String> = [
        "the", "of", "for", "to", "at", "in", "on", "since", "from", "by", "with", "and", "le", "la", "les", "de", "du", "des",
        "depuis", "pour", "à", "au", "aux", "et", "der", "die", "das", "dem", "den", "seit", "für", "von", "mit", "und", "el",
        "los", "las", "del", "desde", "para", "con", "en", "y",
    ]

    /// A count of shares or units: a holding, never a charge.
    private static let holding = try? NSRegularExpression(pattern:
        #"\d[\d.,]*\s*(?:shares?|units?|anteile|stück|actions|parts|acciones|participaciones|株|口|أسهم|سهم)(?!\p{L})"#,
        options: [.caseInsensitive])

    /// The last word of a card's own name ("Wells Fargo Card", "Visa Kreditkarte"): a bill to pay it is money moved.
    private static let ownCard: Set<String> = ["card", "cards", "karte", "kreditkarte", "carte", "tarjeta", "カード", "بطاقة"]

    static func isOwnCard(_ name: String) -> Bool {
        name.lowercased().split { !$0.isLetter }.last.map { ownCard.contains(String($0)) } ?? false
    }

    private static func isDayWord(_ word: String) -> Bool {
        ["mon", "tue", "tues", "wed", "thu", "thur", "thurs", "fri", "sat", "sun", "monday", "tuesday", "wednesday", "thursday",
         "friday", "saturday", "sunday", "am", "pm"].contains(word)
    }

    /// A person addressed by a title ("M. Paul Durand", "Mrs J Smith", "Frau Weber"): a card's holder or someone paid, never a
    /// merchant.
    private static let personByTitle = try? NSRegularExpression(pattern:
        #"^(?:mr|mrs|ms|miss|mx|m|mme|mlle|herr|frau|sr|sra|srta|dr)\.?\s+\p{L}"#, options: [.caseInsensitive])

    private static let countOfRows = try? NSRegularExpression(pattern:
        #"^\d+\s+(?:\p{L}+\s+)?(?:payments?|transactions?|charges?|items?|bills?|subscriptions?|txns?|"#
        + #"zahlungen|umsätze|buchungen|paiements|opérations|prélèvements|pagos|movimientos|cargos|recibos)\b"#, options: [.caseInsensitive])

    /// A name a row can carry: not an amount ("$4,800/mo"), not a word that is never a name alone ("of", "il", "day"), and
    /// not letters of a script the rest of the page does not use ("що" on an English page, a Korean letter beside "$420").
    /// `scripts` counts the page's runs in each script.
    /// `payments`: the page codes its rows by kind of payment ("BP", "DD"), where a titled person is someone paid.
    static func looksLikeAName(_ name: String, scripts: [Script: Int], payments: Bool = false) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.contains(where: \.isNumber), !statementMoneyFigures(in: trimmed).isEmpty { return false }
        let letters = trimmed.filter(\.isLetter)
        guard letters.count >= 2 else { return false }
        let words = trimmed.lowercased().split { !$0.isLetter }.map(String.init)
        if words.allSatisfy({ notNames.contains($0) || notMerchants.contains($0) || isMonthName($0) || currencyCodes.contains($0.uppercased()) }) {
            return false
        }
        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        if !payments, personByTitle?.firstMatch(in: trimmed, range: range) != nil { return false }
        // R20 (a): what a row says about itself ("Last paid on 01 Jan", "Scheduled payment") is its detail, never its name.
        if isRowDetail(trimmed) { return false }
        // R19 (c): a phrase that says how often or how much ("Par mois", "Planned Spend", "Overspent", "Monatlich"), and a
        // caption broken across lines, its name ending in an article or a preposition ("Évolution depuis le").
        if words.allSatisfy({ howOftenOrMuch.contains($0) || notNames.contains($0) || isMonthName($0) }) { return false }
        let spaced = trimmed.lowercased().split(whereSeparator: \.isWhitespace)
        if spaced.count >= 2, let last = spaced.last, danglingWords.contains(String(last)) { return false }
        // R17: a holding ("23.796 shares", "12 Anteile"), a day of the week alone ("MON").
        if trimmed.contains(where: \.isNumber), holding?.firstMatch(in: trimmed, range: range) != nil { return false }
        if words.allSatisfy({ isDayWord($0) }) { return false }
        // A count of rows ("3 upcoming payments", "2 transactions"): a summary of a list, not one of its rows.
        if countOfRows?.firstMatch(in: trimmed, range: range) != nil { return false }
        // A script no other run on the page is written in: letters Vision made out of a logo or a picture.
        for script in Set(letters.compactMap(Script.of)) where script != .latin && (scripts[script] ?? 0) <= 1 {
            return false
        }
        return true
    }

    /// The scripts a page is written in, by how many runs use each.
    static func scripts(of observations: [TextObservation]) -> [Script: Int] {
        var counts: [Script: Int] = [:]
        for run in observations {
            for script in Set(run.text.compactMap(Script.of)) { counts[script, default: 0] += 1 }
        }
        return counts
    }

    /// A script, as a page is written in it: Japanese kana and the characters written with it are one (a Japanese page's
    /// dates and headings are in kanji, its names often in katakana).
    enum Script: Hashable, Sendable {
        case latin, cyrillic, greek, arabic, hebrew, hangul, japaneseOrChinese, thai, devanagari

        static func of(_ character: Character) -> Script? {
            guard character.isLetter, let scalar = character.unicodeScalars.first?.value else { return nil }
            switch scalar {
            case 0x0041...0x024F, 0x1E00...0x1EFF: return .latin
            case 0x0370...0x03FF: return .greek
            case 0x0400...0x052F: return .cyrillic
            case 0x0590...0x05FF: return .hebrew
            case 0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF, 0xFB50...0xFEFF: return .arabic
            case 0x0900...0x097F: return .devanagari
            case 0x0E00...0x0E7F: return .thai
            case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: return .hangul
            case 0x3040...0x30FF, 0xFF66...0xFF9F, 0x4E00...0x9FFF, 0x3400...0x4DBF: return .japaneseOrChinese
            default: return nil
            }
        }
    }

    // MARK: - E5 Money in, and a row's kind of spending

    /// Money coming in, named by the row's words wherever they sit (its name or a line under it): pay before payday, a deposit,
    /// cash back, interest earned, a refund, money redeemed or earned, in the app's languages.
    private static let moneyInWords = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:early\s+pay|payday|deposit(?:ed)?|direct\s+dep|cash\s?back|interest\s+(?:earned|paid)|refund(?:ed)?|"#
        + #"redeemed|earned|reimburse(?:d|ment)|money\s+(?:in|received)|received|credited|"#
        + #"verdiente\s+zinsen|zinsen\s+erhalten|gutgeschrieben|intérêts\s+(?:gagnés|versés|perçus)|crédité|"#
        + #"intereses\s+(?:ganados|abonados|generados)|abonado|acreditado|受取利息|"#
        + #"einzahlung|zinsgutschrift|rückerstattung|erstattet|dépôt|remboursé|intérêts|depósito|reembolsado|intereses|devolución|"#
        + #"キャッシュバック|利息|返金|入金|استرداد|إيداع|كاش\s?باك)(?!\p{L})"#, options: [.caseInsensitive])

    /// Money in by a payer on the row's own name ("Early Pay ACH from FEDEX", "Transfer from Holiday"): a charge names who is
    /// paid, never who pays.
    private static let fromPayer = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:from|von|de\s+la\s+part\s+de|desde|من)\s+\p{L}"#, options: [.caseInsensitive])

    static func isMoneyIn(name: String, sublines: [String]) -> Bool {
        let all = ([name] + sublines).joined(separator: "  ")
        let range = { (text: String) in NSRange(location: 0, length: (text as NSString).length) }
        if moneyInWords?.firstMatch(in: all, range: range(all)) != nil { return true }
        return fromPayer?.firstMatch(in: name, range: range(name)) != nil
    }

    /// A row's kind of spending, as the bank files it, when that kind is a subscription ("17:00 Subscriptions"): a repeat mark.
    private static let subscriptionKind = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:subscriptions?|abos?|abonnements?|suscripci(?:ó|o)n(?:es)?|assinaturas?|サブスク(?:リプション)?|اشتراكات?)(?!\p{L})"#,
        options: [.caseInsensitive])

    /// A renewal's or a trial's words ("Renews Dec 19", "Trial ends", "Verlängert sich"): a list of subscriptions, where a row
    /// may stand without its price.
    private static let renewalWords = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:renews?|renewal|trial\s+ends|free\s+trial|verlängert|testphase|se\s+renouvelle|renouvellement|essai|"#
        + #"se\s+renueva|renovación|prueba|更新日?|トライアル|يتجدد|تجربة)(?!\p{L})"#, options: [.caseInsensitive])

    static func namesARenewal(_ text: String) -> Bool {
        renewalWords?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// R16 (e): a row of buttons or tabs ("Add money  Move  Details  More", "Menu  Inbox  Products  Log out"): three runs or
    /// more of a word or two each, spread across the line, and no figure. Never a name, never part of a row.
    static func isButtonRow(_ line: VisualLine) -> Bool {
        let runs = line.parts.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        guard runs.count >= 3, runs.allSatisfy({ run in
            run.text.count <= 16 && run.text.split(separator: " ").filter { $0.contains(where: \.isLetter) }.count <= 2
                && !run.text.contains(where: \.isNumber)
                && run.text.contains(where: \.isLetter)
        }) else { return false }
        let gaps = zip(runs, runs.dropFirst()).map { $1.boundingBox.minX - $0.boundingBox.maxX }
        return gaps.allSatisfy { $0 >= 0.02 }
    }

    /// An account's own number under its name ("DE07 1203 0000 1367 7269 36", "20-00-00 12345678"): never a day, nor a name.
    private static let accountNumber = try? NSRegularExpression(pattern:
        #"^\s*(?:[A-Z]{2}\d{2}(?:\s?[0-9A-Z]{4}){2,}(?:\s?[0-9A-Z]{1,4})?|\d{2}-\d{2}-\d{2}\s*[•·]?\s*\d{6,8})\s*$"#)

    static func isAccountNumber(_ text: String) -> Bool {
        accountNumber?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// A span of days ("（8月1日～8月31日）", "2-8 Mar 2026", "Nov 1 – Nov 30"): the period a summary covers, never a day over
    /// rows.
    private static let dateRange = try? NSRegularExpression(pattern:
        #"\d\s*日?\s*[～〜~]\s*\d|\d{1,2}\s*[-–—]\s*\d{1,2}\s+\p{L}{3,}|\d{1,2}[./]\d{1,2}\.?\s*[-–—]\s*\d{1,2}[./]\d{1,2}|\p{L}{3,}\.?\s+\d{1,2}\s*[-–—]\s*(?:\p{L}{3,}\.?\s+)?\d{1,2}(?![\d/.]|,\d)|"#
        + #"\d{1,2}\s+\p{L}{3,}\.?\s*[-–—]\s*\d{1,2}\s+\p{L}{3,}"#)

    static func isDateRange(_ text: String) -> Bool {
        dateRange?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    static func filesAsSubscription(_ text: String) -> Bool {
        subscriptionKind?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
}
