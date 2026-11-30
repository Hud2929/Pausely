import CoreGraphics
import Foundation

/// Bank and card statements for `ScreenshotParser`: a table read by the x positions of its header, a statement
/// cropped from its middle read by the shape of its rows, the bank's own words around a merchant's name, and
/// how often charges repeat from the days between them. The rule above all: never a wrong number. A row this
/// can't place is left out; a balance, a deposit or a credit is never shown as a price.
extension ScreenshotParser {

    // MARK: - What a statement line holds

    /// A statement row taken as a charge: its text with the figures taken out, and the charge.
    struct StatementCharge {
        let text: String
        let amount: Decimal
        let currency: String
        let currencyAssumed: Bool
    }

    enum StatementLine {
        case charge(StatementCharge)
        /// Money in, a credit, a balance, or a line of the table with nothing in the money-out column.
        case notACharge
    }

    /// The currency a figure with a symbol is in, and whether that was decided for the reader rather than read. A
    /// bare "$" is the reader's own money when it is written with "$" (US, Canadian, Mexican…) and the US dollar
    /// otherwise: forty dollars on a screenshot are not forty riyals. "¥" is the yuan for a reader whose money is the
    /// yuan, and the yen for anyone else. A figure with no symbol at all is in the reader's money (not decided here).
    static func figureCurrency(_ money: ReceiptTextAnalyzer.Money, written: String, reader: String) -> (code: String, assumed: Bool) {
        if page.marksMisread { return (reader, true) }
        guard let code = money.currency else {
            return (MoneyFormat.dollarSignCurrencies.contains(reader) ? reader : "USD", true)
        }
        if code == "JPY", reader == "CNY", written.contains("¥") || written.contains("￥") { return ("CNY", true) }  // money-guard: reads the symbol on a screenshot
        return (code, false)
    }

    /// A figure on a statement line and where it sits across the page.
    private struct Figure {
        let amount: Decimal
        /// Nil for a bare number, which is in the reader's money (or the header's).
        let currency: String?
        var currencyAssumed = false
        let minus: Bool
        let plus: Bool
        /// "CR" after it: money back on a card.
        let credit: Bool
        let range: NSRange
        let minX: CGFloat
        let maxX: CGFloat
    }

    // MARK: - The table's header

    struct StatementTable {
        enum Column { case date, details, moneyOut, moneyIn, balance }
        struct Span {
            let column: Column
            let minX: CGFloat
            let maxX: CGFloat
        }
        let headerIndex: Int
        let spans: [Span]
        /// A currency the header names ("Amount (CAD)", "Betrag (€)").
        let currency: String?
        /// The header says "($)": its bare numbers are dollars, the reader's own when the reader's money is a dollar.
        var namesDollars = false

        func has(_ column: Column) -> Bool { spans.contains { $0.column == column } }

        /// The column a figure falls in: the header it overlaps most, else the nearest one.
        func column(minX: CGFloat, maxX: CGFloat) -> Column? {
            var best: (column: Column, overlap: CGFloat)?
            for span in spans {
                let overlap = min(maxX, span.maxX) - max(minX, span.minX)
                if overlap > 0, overlap > (best?.overlap ?? 0) { best = (span.column, overlap) }
            }
            if let best { return best.column }
            let mid = (minX + maxX) / 2
            return spans.min { abs(($0.minX + $0.maxX) / 2 - mid) < abs(($1.minX + $1.maxX) / 2 - mid) }?.column
        }
    }

    /// The words of a statement's column headers, longest first so "trans date" is one date and not a description.
    private static let headerWords: [(word: String, column: StatementTable.Column)] = {
        let words: [(String, StatementTable.Column)] = [
            ("transaction date", .date), ("trans date", .date), ("trans. date", .date), ("posting date", .date), ("post date", .date),
            ("value date", .date), ("date", .date), ("datum", .date), ("buchungstag", .date), ("buchungsdatum", .date),
            ("wertstellung", .date), ("valuta", .date), ("fecha valor", .date), ("fecha", .date), ("取引日", .date), ("日付", .date),
            ("التاريخ", .date),
            ("description", .details), ("details", .details), ("transaction", .details), ("particulars", .details), ("payee", .details),
            ("merchant", .details), ("narrative", .details), ("beschreibung", .details), ("verwendungszweck", .details),
            ("buchungstext", .details), ("libellé", .details), ("libelle", .details), ("opération", .details), ("operation", .details),
            ("descripción", .details), ("descripcion", .details), ("concepto", .details), ("detalle", .details), ("摘要", .details),
            ("内容", .details), ("الوصف", .details), ("البيان", .details),
            ("withdrawals", .moneyOut), ("withdrawal", .moneyOut), ("money out", .moneyOut), ("paid out", .moneyOut), ("debits", .moneyOut),
            ("debit", .moneyOut), ("amount", .moneyOut), ("charges", .moneyOut), ("soll", .moneyOut), ("belastung", .moneyOut),
            ("betrag", .moneyOut), ("débit", .moneyOut), ("montant", .moneyOut), ("cargos", .moneyOut), ("cargo", .moneyOut),
            ("retiros", .moneyOut), ("importe", .moneyOut), ("お引出し", .moneyOut), ("出金", .moneyOut), ("金額", .moneyOut),
            ("مدين", .moneyOut), ("المبلغ", .moneyOut),
            ("deposits", .moneyIn), ("deposit", .moneyIn), ("money in", .moneyIn), ("paid in", .moneyIn), ("credits", .moneyIn),
            ("credit", .moneyIn), ("haben", .moneyIn), ("gutschrift", .moneyIn), ("crédits", .moneyIn), ("crédit", .moneyIn),
            ("abonos", .moneyIn), ("ingresos", .moneyIn), ("depósitos", .moneyIn), ("お預入れ", .moneyIn), ("入金", .moneyIn),
            ("دائن", .moneyIn), ("إيداع", .moneyIn),
            ("balance", .balance), ("kontostand", .balance), ("saldo", .balance), ("solde", .balance), ("残高", .balance),
            ("الرصيد", .balance), ("رصيد", .balance)
        ]
        return words.sorted { $0.0.count > $1.0.count }.map { (word: $0.0, column: $0.1) }
    }()

    /// What else a header may hold besides its column names: "($)", "(CAD)", "&", "and".
    private static let headerFillers: Set<String> = ["and", "in", "of", "de", "du", "des", "la", "le", "en", "y", "und", "the", "op"]

    /// The header words in a text and where each starts; nil when the text holds anything a header doesn't.
    private static func headerMatches(_ text: String) -> [(range: NSRange, column: StatementTable.Column)]? {
        let lower = text.lowercased() as NSString
        let rest = NSMutableString(string: lower)
        var found: [(range: NSRange, column: StatementTable.Column)] = []
        func isLetter(at index: Int) -> Bool {
            guard index >= 0, index < lower.length, let scalar = UnicodeScalar(lower.character(at: index)) else { return false }
            return CharacterSet.letters.contains(scalar)
        }
        for entry in headerWords {
            // Latin words stand alone ("credit" is not inside "accredited"); Japanese and Arabic ones need not.
            let latin = entry.word.unicodeScalars.allSatisfy { $0.value < 0x0590 }
            var search = NSRange(location: 0, length: lower.length)
            while true {
                let range = rest.range(of: entry.word, options: [], range: search)
                guard range.location != NSNotFound else { break }
                let end = range.location + range.length
                if !latin || (!isLetter(at: range.location - 1) && !isLetter(at: end)) {
                    rest.replaceCharacters(in: range, with: String(repeating: " ", count: range.length))
                    found.append((range, entry.column))
                }
                search = NSRange(location: end, length: lower.length - end)
            }
        }
        // Everything else must be a filler, a currency or punctuation.
        for word in (rest as String).split(whereSeparator: { !$0.isLetter }) {
            let token = String(word)
            if headerFillers.contains(token) || ReceiptTextAnalyzer.currencyCodes.contains(token.uppercased()) { continue }
            return nil
        }
        return found.sorted { $0.range.location < $1.range.location }
    }

    /// A statement's column header: two or more column names, one of them money, and nothing else on the line.
    static func statementTable(in lines: [VisualLine]) -> StatementTable? {
        lines.indices.lazy.compactMap { header(at: $0, in: lines) }.first
    }

    private static func header(at index: Int, in lines: [VisualLine]) -> StatementTable? {
        let line = lines[index]
        guard !line.text.contains(where: \.isNumber), let all = headerMatches(line.text) else { return nil }
        let columns = Set(all.map(\.column))
        guard columns.count >= 2, !columns.isDisjoint(with: [.moneyOut, .moneyIn, .balance]) else { return nil }
        var spans: [StatementTable.Span] = []
        for part in line.parts {
            guard let matches = headerMatches(part.text), !matches.isEmpty else { continue }
            let box = part.boundingBox
            if matches.count == 1 {
                spans.append(.init(column: matches[0].column, minX: box.minX, maxX: box.maxX))
                continue
            }
            // Columns Vision read as one run ("Withdrawals ($) Deposits ($)"): each from its word to the next.
            let length = CGFloat((part.text as NSString).length)
            for (i, match) in matches.enumerated() {
                let start = CGFloat(match.range.location) / length
                let end = i + 1 < matches.count ? CGFloat(matches[i + 1].range.location) / length : 1
                spans.append(.init(column: match.column, minX: box.minX + box.width * start, maxX: box.minX + box.width * end))
            }
        }
        let tokens = line.text.components(separatedBy: CharacterSet(charactersIn: "()[]")).map { $0.trimmingCharacters(in: .whitespaces) }
        let named = tokens.lazy.compactMap { ReceiptTextAnalyzer.currencyCode(forToken: $0) }.first
        return StatementTable(headerIndex: index, spans: spans, currency: named, namesDollars: named == nil && tokens.contains("$"))  // money-guard: reads the symbol on a screenshot
    }

    /// A statement's own section titles, and which way the money under each goes: "Deposits and additions" over
    /// money in, "Electronic withdrawals" over money out (a US checking statement repeats one header in each).
    static func sectionFlow(_ text: String) -> Flow? {
        let lower = text.lowercased().trimmingCharacters(in: .whitespaces)
        guard !lower.contains(where: \.isNumber), lower.split(separator: " ").count <= 6 else { return nil }
        if moneyInSections.contains(where: lower.hasPrefix) { return .into }
        if moneyOutSections.contains(where: lower.hasPrefix) { return .out }
        return nil
    }

    private static let moneyInSections = [
        "deposits", "deposit", "credits", "other credits", "payments and credits", "payments & credits", "payments and other credits",
        "payments, credits", "money in", "paid in", "additions", "electronic deposits", "gutschriften", "eingänge",
        "zahlungseingänge", "crédits", "versements", "dépôts", "abonos", "ingresos", "depósitos", "入金", "お預入れ", "الإيداعات", "إيداعات"
    ]
    private static let moneyOutSections = [
        "withdrawal", "electronic withdrawal", "other withdrawal", "atm & debit card withdrawals", "atm and debit card withdrawals",
        "checks paid", "cheques", "purchase", "new charges", "charges", "fee", "interest charged", "cash advance", "debit", "other debit",
        "money out", "paid out", "lastschriften",
        "belastungen", "abbuchungen", "einkäufe", "débits", "prélèvements", "achats", "cargos", "compras", "retiros", "出金", "お引出し", "السحوبات"
    ]

    // MARK: - Figures on a statement line

    /// A bare amount as statements print them: two decimals ("16.49", "2,325.06", "1.204,33"), three for dinars and
    /// rials, none for whole-unit currencies. A trailing "CR" marks a credit; a trailing "DR", "DB" or minus, a debit.
    private static func bareAmountRegex(for currency: String) -> NSRegularExpression? {
        let grouped = #"\d{1,3}(?:[,.\x{00A0}\x{202F}]\d{3})+"#
        let number: String
        if ReceiptTextAnalyzer.wholeUnitCurrencies.contains(currency) {
            number = #"(?:\#(grouped)|[1-9]\d{0,6})"#
        } else {
            let places = ReceiptTextAnalyzer.threeDecimalCurrencies.contains(currency) ? 3 : 2
            number = #"(?:\#(grouped)|\d+)[.,]\d{\#(places)}"#
        }
        return try? NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}.,/:#*])([-−–+])?\s?("# + number + #")(?:\s?(CR|DR|DB)(?![\p{L}])|([-−])(?![\p{N}]))?(?![\p{L}\p{N}]|[.,/:]\d)"#)
    }

    private static let bareRegexes: [String: NSRegularExpression] = {
        var out: [String: NSRegularExpression] = [:]
        for code in ["USD", "JPY", "KWD"] { out[code] = bareAmountRegex(for: code) }
        return out
    }()

    private static func bareRegex(for currency: String) -> NSRegularExpression? {
        if ReceiptTextAnalyzer.wholeUnitCurrencies.contains(currency) { return bareRegexes["JPY"] }
        if ReceiptTextAnalyzer.threeDecimalCurrencies.contains(currency) { return bareRegexes["KWD"] }
        return bareRegexes["USD"]
    }

    /// Every figure in one OCR run, with or without a currency, placed across the page by its share of the run.
    private static func figures(in part: TextObservation, defaultCurrency: String, bareOnly: Bool) -> [Figure] {
        let text = part.text
        let ns = text as NSString
        let length = CGFloat(max(ns.length, 1))
        let box = part.boundingBox
        func place(_ range: NSRange) -> (CGFloat, CGFloat) {
            (box.minX + box.width * CGFloat(range.location) / length,
             box.minX + box.width * CGFloat(range.location + range.length) / length)
        }
        func sign(before location: Int) -> (minus: Bool, plus: Bool) {
            let lead = ns.substring(to: location).trimmingCharacters(in: .whitespaces)
            return (lead.hasSuffix("-") || lead.hasSuffix("−") || lead.hasSuffix("–") || lead.hasSuffix("("), lead.hasSuffix("+"))
        }
        var out: [Figure] = []
        /// A sign written after the figure: "16.49-", "16.49 DR", "16.49 DB" are money out like a leading minus.
        func trailingMinus(after location: Int) -> Bool {
            let after = ns.substring(from: location).trimmingCharacters(in: .whitespaces).uppercased()
            return after.hasPrefix("-") || after.hasPrefix("−") || ["DR", "DB"].contains { after.hasPrefix($0) && !after.dropFirst(2).contains(where: \.isLetter) }
        }
        if !bareOnly {
            for figure in statementMoneyFigures(in: text) {
                let end = figure.range.location + figure.range.length
                let after = ns.substring(from: end).trimmingCharacters(in: .whitespaces)
                let (minX, maxX) = place(figure.range)
                let (minus, plus) = sign(before: figure.range.location)
                let currency = figureCurrency(figure.money, written: ns.substring(with: figure.range), reader: defaultCurrency)
                out.append(Figure(amount: figure.money.amount, currency: currency.code, currencyAssumed: currency.assumed,
                                  minus: minus || trailingMinus(after: end), plus: plus, credit: after.uppercased().hasPrefix("CR"),
                                  range: figure.range, minX: minX, maxX: maxX))
            }
        }
        for match in bareRegex(for: defaultCurrency)?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            guard !out.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }),
                  let parsed = ReceiptTextAnalyzer.parseAmount(ns.substring(with: match.range(at: 2)), currency: defaultCurrency)
            else { continue }
            let signText = match.range(at: 1).location != NSNotFound ? ns.substring(with: match.range(at: 1)) : ""
            let mark = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : ""
            let (minX, maxX) = place(match.range)
            let trailingMinus = match.range(at: 4).location != NSNotFound
            out.append(Figure(amount: parsed.value, currency: nil, minus: ["-", "−", "–"].contains(signText) || ["DR", "DB"].contains(mark) || trailingMinus,
                              plus: signText == "+", credit: mark == "CR", range: match.range, minX: minX, maxX: maxX))
        }
        return out.sorted { $0.range.location < $1.range.location }
    }

    private static func isPlausibleCharge(_ amount: Decimal, currency: String) -> Bool {
        amount > 0 && amount < largestCharge(in: currency)
    }

    /// `ReceiptTextAnalyzer.moneyFigures`, with a thousands group written with a space read whole: "1 204,33 €" is
    /// 1204.33, not 204.33. When the digits before the space could be a day ("Nov 03 204,33 €") the figure is left
    /// out rather than guessed.
    static func statementMoneyFigures(in text: String) -> [(money: ReceiptTextAnalyzer.Money, range: NSRange)] {
        let ns = text as NSString
        let figures: [(money: ReceiptTextAnalyzer.Money, range: NSRange)] = ReceiptTextAnalyzer.moneyFigures(in: text).compactMap { figure in
            // A figure followed by "%" is a share or a change, never money (R17; "11 %" in French).
            let rest = ns.substring(from: figure.range.location + figure.range.length)
            if rest.trimmingCharacters(in: .whitespaces).hasPrefix("%") { return nil }
            // R20 (d): an amount cut by the edge or by something drawn over it ("$2,3C", "$74.3", "$1,2…"): a letter glued
            // to its last digit (not a currency's code or a credit mark), an ellipsis after it, or one digit after its
            // separator. Never read.
            let glued = rest.prefix { $0.isLetter && $0.isASCII }
            if !glued.isEmpty, !currencyCodes.contains(glued.uppercased()), !["CR", "DR", "DB"].contains(glued.uppercased()) { return nil }
            if rest.hasPrefix("…") || rest.hasPrefix("..") { return nil }
            if ns.substring(with: figure.range).range(of: #"\d[.,]\d$"#, options: .regularExpression) != nil { return nil }
            let body = ns.substring(with: figure.range)
            guard let firstDigit = body.firstIndex(where: \.isNumber) else { return figure }
            let digitsStart = figure.range.location + body.distance(from: body.startIndex, to: firstDigit)
            let number = body[firstDigit...].prefix { $0.isNumber || $0 == "," || $0 == "." }
            let whole = number.split(whereSeparator: { $0 == "," || $0 == "." }).first.map(String.init) ?? ""
            guard whole.count == 3, number.filter({ $0 == "," || $0 == "." }).count <= 1,
                  let lead = spaceGroupLead?.firstMatch(in: ns.substring(to: digitsStart),
                                                        range: NSRange(location: 0, length: digitsStart)) else { return figure }
            let group = ns.substring(with: lead.range(at: 2))
            let before = lead.range(at: 1).location != NSNotFound ? ns.substring(with: lead.range(at: 1)) : ""
            if let word = before.split(separator: " ").last, isMonthName(String(word)) { return nil }
            guard let thousands = Decimal(string: group) else { return figure }
            let start = lead.range(at: 2).location
            let range = NSRange(location: start, length: figure.range.location + figure.range.length - start)
            return (ReceiptTextAnalyzer.Money(amount: thousands * 1000 + figure.money.amount, currency: figure.money.currency), range)
        }
        // Indian grouping, read whole or not at all: "₹1,25,000.00" is 125000.00, never 1.25 or 25,000.00.
        let grouped = indianGrouped?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []
        guard !grouped.isEmpty else { return figures }
        var whole = figures.filter { figure in !grouped.contains { NSIntersectionRange($0.range, figure.range).length > 0 } }
        for token in grouped {
            guard let read = figures.first(where: { NSIntersectionRange($0.range, token.range).length > 0 }),
                  let amount = Decimal(string: ns.substring(with: token.range).replacingOccurrences(of: ",", with: "")) else { continue }
            whole.append((ReceiptTextAnalyzer.Money(amount: amount, currency: read.money.currency), NSUnionRange(read.range, token.range)))
        }
        return whole.sorted { $0.range.location < $1.range.location }
    }

    /// One to three digits and a space right before a figure, after the start of the line, a sign or a gap, or a word.
    private static let spaceGroupLead = try? NSRegularExpression(pattern: #"(^|.*[\s+\-−–(])(\d{1,3})[ \x{00A0}]$"#)

    // MARK: - Reading the table, and a statement without one

    /// Every line under a statement's header, read by its columns: a figure in the money-out column is the charge,
    /// one in the money-in column makes the row income, and the balance column is never a price.
    static func readStatementTable(_ first: StatementTable, lines: [VisualLine], defaultCurrency: String,
                                   now: Date, calendar: Calendar) -> [Int: StatementLine] {
        struct Row { let index: Int; let table: StatementTable; let out: Figure; let balance: Figure?; var text: String }
        var rows: [Row] = []
        var result: [Int: StatementLine] = [:]
        /// The last line of the last row read, its own or the rest of its words (T1).
        var rowEnd: Int?
        var table = first
        var section = lines[..<first.headerIndex].reversed().lazy.compactMap { sectionFlow($0.text) }.first
        for index in lines.indices where index > first.headerIndex {
            result[index] = .notACharge
            // Each section of a statement may bring its own header, and says which way its money goes.
            if let next = header(at: index, in: lines) {
                table = next
                continue
            }
            var placed: [(figure: Figure, column: StatementTable.Column?)] = []
            var kept: [String] = []
            for part in lines[index].parts {
                let found = figures(in: part, defaultCurrency: defaultCurrency, bareOnly: false)
                placed += found.map { ($0, table.column(minX: $0.minX, maxX: $0.maxX)) }
                var remainder = part.text
                for figure in found.reversed() {
                    remainder = (remainder as NSString).replacingCharacters(in: figure.range, with: " ")
                }
                kept.append(remainder.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-−–+"))))
            }
            // T1: the row above's words, wrapped onto this line.
            if placed.isEmpty, let last = rows.last, rowEnd == index - 1,
               wrapsDescription(lines[index], under: lines[last.index], above: lines[index - 1], figuresMinX: last.out.minX,
                                now: now, calendar: calendar) {
                rows[rows.count - 1].text += "  " + lines[index].text
                rowEnd = index
                continue
            }
            if placed.isEmpty, let flow = sectionFlow(lines[index].text) { section = flow }
            if section == .into || placed.contains(where: { $0.column == .moneyIn }) { continue }
            guard let out = placed.first(where: { $0.column == .moneyOut })?.figure, !out.credit else { continue }
            rows.append(Row(index: index, table: table, out: out, balance: placed.first { $0.column == .balance }?.figure,
                            text: kept.filter { !$0.isEmpty }.joined(separator: "  ")))
            rowEnd = index
        }
        // One amount column. Beside a balance, a minus is money out, or else the balances say which way. With no
        // balance the sign most rows carry is the charges' (a card prints purchases plain and payments with a minus,
        // a bank account its debits with a minus and deposits plain); when as many carry each, none is read.
        let anyMinus = rows.contains { $0.out.minus }
        let minusRows = rows.filter { $0.out.minus }.count, plainRows = rows.filter { !$0.out.minus && !$0.out.plus }.count
        let flow = flows(rows.map { ($0.out.amount, $0.balance?.amount) })
        for (position, row) in rows.enumerated() {
            if row.out.plus { continue }
            if !row.table.has(.moneyIn) {
                if row.table.has(.balance) {
                    if anyMinus ? !row.out.minus : flow[position] == .into { continue }
                } else if minusRows == plainRows || row.out.minus != (minusRows > plainRows) {
                    continue
                }
            }
            let headerDollar = MoneyFormat.dollarSignCurrencies.contains(defaultCurrency) ? defaultCurrency : "USD"
            let currency = row.out.currency ?? row.table.currency ?? (row.table.namesDollars ? headerDollar : defaultCurrency)
            guard isPlausibleCharge(row.out.amount, currency: currency) else { continue }
            let assumed = row.out.currency == nil ? row.table.currency == nil : row.out.currencyAssumed
            result[row.index] = .charge(StatementCharge(text: row.text, amount: row.out.amount, currency: currency, currencyAssumed: assumed))
        }
        return result
    }

    /// A statement cropped from its middle, with no header to name the columns: a row that starts with a date and ends
    /// in one or two bare amounts. The first is the charge, never the last (that is the balance); the balances of
    /// neighbouring rows show money in. A row with a sign, a "CR" or more figures than that is not read.
    static func readStatementRows(_ lines: [VisualLine], defaultCurrency: String, now: Date, calendar: Calendar) -> [Int: StatementLine] {
        struct Row { let index: Int; let amount: Figure; let balance: Figure?; var text: String }
        var rows: [Row] = []
        var result: [Int: StatementLine] = [:]
        var section: Flow?
        var rowEnd: Int?
        for (index, line) in lines.enumerated() {
            // T1: the row above's words, wrapped onto this line.
            if let last = rows.last, rowEnd == index - 1,
               let figuresMinX = lines[last.index].parts.filter({ !figures(in: $0, defaultCurrency: defaultCurrency, bareOnly: true).isEmpty })
                .map(\.boundingBox.minX).min(),
               wrapsDescription(line, under: lines[last.index], above: lines[index - 1], figuresMinX: figuresMinX, now: now, calendar: calendar) {
                rows[rows.count - 1].text += "  " + line.text
                result[index] = .notACharge
                rowEnd = index
                continue
            }
            if let flow = sectionFlow(line.text) { section = flow }
            guard ReceiptTextAnalyzer.moneyFigures(in: line.text).isEmpty,
                  stripLeadingDate(from: line.text, now: now, calendar: calendar).date != nil else { continue }
            let part = TextObservation(text: line.text, boundingBox: .zero)
            let found = figures(in: part, defaultCurrency: defaultCurrency, bareOnly: true)
            let ns = line.text as NSString
            // The figures that end the line, with nothing but spaces between them.
            var tail: [Figure] = []
            var end = ns.length
            for figure in found.reversed() {
                let gap = ns.substring(with: NSRange(location: figure.range.location + figure.range.length,
                                                     length: end - figure.range.location - figure.range.length))
                guard gap.trimmingCharacters(in: .whitespaces).isEmpty else { break }
                tail.insert(figure, at: 0)
                end = figure.range.location
            }
            guard let first = tail.first else { continue }
            let text = ns.substring(to: first.range.location)
            guard text.contains(where: \.isLetter) else { continue }
            result[index] = .notACharge
            guard section != .into, tail.count <= 2, !tail.contains(where: { $0.credit || $0.minus || $0.plus }) else { continue }
            rows.append(Row(index: index, amount: first, balance: tail.count == 2 ? tail[1] : nil, text: text))
            rowEnd = index
        }
        let flow = flows(rows.map { ($0.amount.amount, $0.balance?.amount) })
        for (position, row) in rows.enumerated() where flow[position] != .into && isPlausibleCharge(row.amount.amount, currency: defaultCurrency) {
            result[row.index] = .charge(StatementCharge(text: row.text, amount: row.amount.amount, currency: defaultCurrency, currencyAssumed: true))
        }
        return result
    }

    enum Flow { case out, into }

    /// Which way each row's money went, read from the running balance: a row's amount is the step between its
    /// balance and the one above it when the list runs oldest first, or below it when it runs newest first. The way
    /// most steps fit decides; a row no step explains is left unknown.
    static func flows(_ rows: [(amount: Decimal, balance: Decimal?)]) -> [Flow?] {
        var result = [Flow?](repeating: nil, count: rows.count)
        guard rows.count >= 2 else { return result }
        var oldestFirst = 0, newestFirst = 0
        for i in 1..<rows.count {
            guard let above = rows[i - 1].balance, let below = rows[i].balance else { continue }
            let step = abs(below - above)
            let fitsBelow = step == rows[i].amount, fitsAbove = step == rows[i - 1].amount
            if fitsBelow && !fitsAbove { oldestFirst += 1 }
            if fitsAbove && !fitsBelow { newestFirst += 1 }
        }
        guard oldestFirst != newestFirst else { return result }
        for i in 1..<rows.count {
            guard let above = rows[i - 1].balance, let below = rows[i].balance else { continue }
            let step = below - above
            if oldestFirst > newestFirst, abs(step) == rows[i].amount { result[i] = step < 0 ? .out : .into }
            if newestFirst > oldestFirst, abs(step) == rows[i - 1].amount { result[i - 1] = step > 0 ? .out : .into }
        }
        return result
    }

    // MARK: - A merchant's name inside the bank's words

    struct BankName {
        let text: String
        /// The bank's words say the charge repeats ("RECURRING PAYMENT", "PRLV SEPA", "Lastschrift").
        let repeats: Bool
        /// The day the bank's words carry ("AUTHORIZED ON 11/19", "CARTE 18/11"), or the row's leading date.
        let date: Date?
    }

    private static let dayToken = #"(\d{1,2}[/.]\d{1,2}(?:[/.]\d{2,4})?)"#

    /// The bank's own words in front of a name, and whether they say it repeats.
    private static let descriptorPrefixes: [(regex: NSRegularExpression?, repeats: Bool)] = [
        (#"recurring\s+(?:card\s+)?(?:payment|pymt|pmt|debit|charge|purchase)(?:\s+authori[sz]ed\s+on\s+\#(dayToken))?"#, true),
        (#"pre-?\s?authori[sz]ed\s+(?:debit|payment|pmt|pymt|dbt)"#, true),
        (#"(?:card\s+)?subscription(?:\s+payment)?"#, true),
        (#"standing\s+order"#, true), (#"direct\s+debit"#, true),
        (#"prlv(?:\s+sepa)?"#, true), (#"pr[ée]l[èe]vement(?:\s+sepa)?"#, true),
        (#"(?:sepa[-\s])?lastschrift"#, true), (#"dauerauftrag"#, true),
        (#"domiciliaci[óo]n"#, true), (#"(?:recibo|adeudo)\s+domiciliado"#, true), (#"口座振替"#, true), (#"خصم مباشر"#, true),
        (#"(?:cargo|pago|cobro)\s+(?:recurrente|autom[áa]tico)"#, true), (#"recurring"#, true),
        (#"(?:pos|point\s+of\s+sale)(?:\s+(?:purchase|debit|pur|pmt))?"#, false),
        (#"(?:(?:visa|mastercard|debit|credit|check)\s+)?card\s+(?:purchase|payment|pmt)(?:\s+authori[sz]ed\s+on\s+\#(dayToken))?(?:\s+(?:to|at))?"#, false),
        (#"purchase(?:\s+authori[sz]ed\s+on\s+\#(dayToken))?"#, false), (#"checkcard\s+\d{4}"#, false),
        (#"visa\s+debit(?:\s+purchase)?"#, false), (#"debit\s+purchase"#, false), (#"(?:debit|credit|check)\s+card"#, false),
        (#"carte(?:\s+x?\d{4})?\s+\#(dayToken)"#, false), (#"paiement\s+(?:par\s+carte|cb)(?:\s+\#(dayToken))?"#, false),
        (#"kartenzahlung"#, false), (#"girocard"#, false), (#"pago\s+con\s+tarjeta"#, false), (#"compra(?:\s+con)?(?:\s+tarjeta)?"#, false),
        (#"contactless(?:\s+payment)?"#, false), (#"online\s+payment"#, false), (#"pending"#, false), (#"cb"#, false),
        (#"n?ach(?:\s*(?:d-|dr|debit))?"#, true), (#"ecs"#, true), (#"upi|imps|neft|rtgs"#, false),
        (#"vir(?:ement)?(?:\s+sepa)?(?:\s+inst)?"#, false), (#"paiement\s+par\s+carte"#, false), (#"カード払い"#, false)
    ].map { (try? NSRegularExpression(pattern: "^" + $0.0 + #"(?=$|[\s*:·\-/])"#, options: [.caseInsensitive]), $0.1) }

    /// A UK statement's code for the kind of payment, in capitals in front of the name ("DD NETFLIX.COM", "SO MR A LANDLORD"):
    /// a direct debit and a standing order repeat; a faster payment and a card's debit need not. "BP", a bill payment, is
    /// also a petrol brand: it is a code only on a page whose other rows carry codes (`PageReading.paymentCodes`).
    private static let paymentCodes: [(regex: NSRegularExpression?, repeats: Bool)] = [
        (#"DDR?|S/?O|STO"#, true), (#"FPO|FPI|DEB|VIS|TFR|BGC|CHQ"#, false)
    ].map { (try? NSRegularExpression(pattern: "^(?:" + $0.0 + #")(?=\s|$)"#), $0.1) }
    private static let billPaymentCode: [(regex: NSRegularExpression?, repeats: Bool)] = [(try? NSRegularExpression(pattern: #"^BP(?=\s)"#), false)]
    private static let wordsInFront = descriptorPrefixes + paymentCodes
    private static let codedWordsInFront = wordsInFront + billPaymentCode
    /// A payee's address after a slash ("NETFLIX COM/netflix@icici"), and the day a card was used after the name
    /// ("CB CARREFOUR CITY 03/11"): neither is the name.
    private static let payeeAddress = try? NSRegularExpression(pattern: #"/[^/\s]*@[^/\s]*$"#)
    private static let trailingCardDay = try? NSRegularExpression(pattern: #"\s+(\d{1,2}/\d{1,2}(?:/\d{2,4})?)$"#)
    /// A reference number the bank prints after its own words ("Direct Debit 123456 AHM HEALTH").
    private static let leadingReference = try? NSRegularExpression(pattern: #"^#?\d{4,}\s+(?=\p{L})"#)

    private static let timeOfDay = #"(?<![\d:/.])\d{1,2}:\d{2}(?::\d{2})?(?:\s?[AaPp]\.?[Mm]\.?)?(?![\d:])"#
    private static let timesOfDay = try? NSRegularExpression(pattern: timeOfDay)
    private static let leadingTimeOfDay = try? NSRegularExpression(pattern: "^" + timeOfDay)
    /// A phone number, the card's last digits after the name, and the runs of spaces they leave.
    private static let descriptorNoise = try? NSRegularExpression(
        pattern: #"(?<![\d-])(?:\+?1[-. ]?)?\(?\d{3}\)?[-. ]\d{3}[-. ]\d{4}(?![\d-])|\s+(?:card|carte|karte)\s+(?:x+|\*+)?\d{4}$"#,
        options: [.caseInsensitive])
    private static let spaces = try? NSRegularExpression(pattern: #"\s{2,}"#)
    private static let amazonMarketplace = try? NSRegularExpression(pattern: #"^AMZN\s+(?:MKTP|MKTPLACE|MARKETPLACE)\b"#, options: [.caseInsensitive])
    private static let amazonPrime = try? NSRegularExpression(pattern: #"^AMZN\s+PRIME\b"#, options: [.caseInsensitive])
    private static let regionSuffix = try? NSRegularExpression(pattern: #",?\s+([A-Z]{2,3})$"#)

    private static func replacing(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        regex?.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template) ?? text
    }

    private static func found(_ regex: NSRegularExpression?, in text: String) -> NSTextCheckingResult? {
        regex?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    /// Two-letter codes of US states and Canadian provinces, as card descriptors end ("BRAMPTON ON", "LOS GATOS CA").
    static let regionCodes: Set<String> = [
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD",
        "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC",
        "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY", "DC",
        "AB", "BC", "MB", "NB", "NL", "NS", "NT", "NU", "ON", "PE", "QC", "SK", "YT",
        // Australia's states, and the codes of countries that card descriptors end with ("Sydney AU", "London GB").
        "NSW", "VIC", "QLD", "TAS", "ACT", "AU", "NZ", "GB", "UK", "US", "IE", "MX", "JP", "FR", "ES", "IT", "NL", "BE", "CH",
        "AT", "SE", "NO", "DK", "FI", "PT", "SG", "HK", "AE", "BR", "ZA", "PL"
    ]

    static let countries: Set<String> = [
        "usa", "us", "united states", "canada", "uk", "gb", "united kingdom", "england", "scotland", "ireland", "france",
        "germany", "deutschland", "spain", "españa", "méxico", "mexico", "japan", "australia", "netherlands", "nederland",
        "belgium", "belgique", "switzerland", "schweiz", "suisse", "austria", "österreich", "italy", "italia", "portugal",
        "sweden", "norway", "denmark", "uae", "saudi arabia", "india"
    ]

    /// The merchant's name inside a bank's descriptor: without the bank's words in front, the transaction and posting
    /// dates, a time of day, a phone number, the card's last digits, or the city and state after it.
    static func bankName(_ raw: String, now: Date, calendar: Calendar, catalog: MerchantCatalog) -> BankName {
        let edge = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—−*:·•|/"))
        var text = replacing(timesOfDay, in: raw, with: " ").trimmingCharacters(in: edge)
        var date: Date?
        var repeats = false
        func takeLeadingDates() {
            for _ in 0..<2 {
                let stripped = stripLeadingDate(from: text, now: now, calendar: calendar)
                guard let day = stripped.date else { return }
                date = date ?? day
                text = stripped.remainder.trimmingCharacters(in: edge)
            }
        }
        takeLeadingDates()
        for _ in 0..<2 {
            let ns = text as NSString
            guard let found = (page.paymentCodes ? codedWordsInFront : wordsInFront).lazy.compactMap({ entry in
                entry.regex?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)).map { ($0, entry.repeats) }
            }).first else { break }
            let match = found.0
            repeats = repeats || found.1
            if match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound {
                date = date ?? extractDateInfo(in: ns.substring(with: match.range(at: 1)), now: now, calendar: calendar).date
            }
            text = ns.substring(from: match.range.location + match.range.length).trimmingCharacters(in: edge)
            text = replacing(leadingReference, in: text, with: "")
            takeLeadingDates()
        }
        text = replacing(payeeAddress, in: text, with: "")
        if let day = found(trailingCardDay, in: text) {
            date = date ?? extractDateInfo(in: (text as NSString).substring(with: day.range(at: 1)), now: now, calendar: calendar).date
            text = (text as NSString).substring(to: day.range.location)
        }
        let worded = strippingRepeatWord(text)
        repeats = repeats || worded.repeats || found(membershipWords, in: raw) != nil
        text = replacing(spaces, in: replacing(descriptorNoise, in: worded.text, with: " "), with: " ").trimmingCharacters(in: edge)
        text = replacing(storeNumberAndTown, in: text, with: "")
        if found(amazonMarketplace, in: text) != nil {
            text = "Amazon"
        } else if found(amazonPrime, in: text) != nil {
            text = "Amazon Prime"
        } else if let product = starDescriptorName(text, catalog: catalog) {
            text = product
        }
        return BankName(text: strippingPlace(text, catalog: catalog), repeats: repeats, date: date)
    }

    /// "PLANET FITNESS BRAMPTON ON" is Planet Fitness: a trailing state or province, and the city before it, come off
    /// when what is left is a known service, or still a name of two words or more.
    private static func strippingPlace(_ text: String, catalog: MerchantCatalog) -> String {
        // "NETFLIX MEXICO": a country after the name of a service the catalog knows comes off.
        let all = text.split(separator: " ")
        for count in [2, 1] where all.count > count && countries.contains(all.suffix(count).joined(separator: " ").lowercased()) {
            let head = all.dropLast(count).joined(separator: " ")
            if let cleaned = cleanCandidateServiceName(head), resolveService(cleaned.name, catalog: catalog).isKnown { return head }
        }
        let ns = text as NSString
        guard let match = found(regionSuffix, in: text), regionCodes.contains(ns.substring(with: match.range(at: 1))) else { return text }
        let words = ns.substring(to: match.range.location).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return text }
        // A town is at most two words; a shared name before one is a shop's (G8), so it does not decide the cut.
        for drop in 0...min(2, words.count - 1) {
            let candidate = words.dropLast(drop).joined(separator: " ")
            if let cleaned = cleanCandidateServiceName(candidate) {
                let resolved = resolveService(cleaned.name, catalog: catalog)
                if resolved.isKnown, sharedNameMeansTheService(resolved.name, raw: text, repeats: false) { return candidate }
            }
        }
        // The page's own town ("Sydney" before "AU" in three rows) comes off even when one word is left.
        if words.count >= 2, let town = words.last, page.towns.contains(town.lowercased()) { return words.dropLast().joined(separator: " ") }
        return (words.count >= 3 ? words.dropLast() : words[...]).joined(separator: " ")
    }

    /// The towns a page's rows print between a name and a region ("BINGE SYDNEY AU", "DISNEY PLUS Sydney AU", "Kayo Sports
    /// Sydney NSW"): a word of letters there after two different names or more is the town, never a word of a name. The
    /// same row twice ("PURE GYM GB") is one name.
    static func pageTowns(_ descriptors: [String]) -> Set<String> {
        var before: [String: Set<String>] = [:]
        for text in descriptors {
            let ns = text as NSString
            guard let match = found(regionSuffix, in: text), regionCodes.contains(ns.substring(with: match.range(at: 1))) else { continue }
            let words = ns.substring(to: match.range.location).lowercased().split(separator: " ")
            guard words.count >= 2, let town = words.last, town.allSatisfy(\.isLetter) else { continue }
            before[String(town), default: []].insert(words.dropLast().joined(separator: " "))
        }
        return Set(before.filter { $0.value.count >= 2 }.keys)
    }

    /// A line that starts with a time of day ("09:14 · Subscription") is a row's detail, never a name.
    static func startsWithTimeOfDay(_ text: String) -> Bool {
        found(leadingTimeOfDay, in: text) != nil
    }

    /// A row's label in front of a merchant and a price ("Prélèvement NETFLIX 13,49 €") is a row; the label alone,
    /// with or without a price, is not.
    static func isLabelOnly(_ text: String, lower: String) -> Bool {
        guard isRowLabel(lower) else { return false }
        let figures = ReceiptTextAnalyzer.moneyFigures(in: text)
        guard let first = figures.first else { return true }
        let name = (text as NSString).substring(to: first.range.location)
        let rest = descriptorPrefixes.lazy.compactMap { $0.regex }.first {
            $0.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) != nil
        }.map { $0.stringByReplacingMatches(in: name, range: NSRange(location: 0, length: (name as NSString).length), withTemplate: "") }
        return (rest ?? "").filter(\.isLetter).count < 2
    }
}
