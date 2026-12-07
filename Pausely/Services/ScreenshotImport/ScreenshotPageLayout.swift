import CoreGraphics
import Foundation

/// The layout of a bank's page around its rows (`ScreenshotParser`): the account's labelled figures, a logo's mark beside a
/// row's name, a middle dot read another way, where the list starts (G9 to G11) and the page's own towns and marks.
extension ScreenshotParser {
    /// The figures an account shows above its list, by their labels, in the app's languages ("Minimum Payment Due",
    /// "Payment Due Date", "Overdraft limit", "Rewards", "Spent this month", "Left to spend", "Kontostand", "Solde"):
    /// never a row, and never the date or the period of the row under them.
    private static let summaryLabel = try? NSRegularExpression(pattern: #"(?i)^(?:(?:total|current|statement|new|available|pending|account|card)\s+)?(?:balance|available(?:\s+(?:funds|now|to\s+spend))?|credit(?:\s+limit)?|limit|overdraft(?:\s+limit)?|minimum(?:\s+payment)?(?:\s+due)?|(?:payment\s+)?due\s+date|amount\s+due|payment\s+due|rewards?|points|cash\s?back|spent(?:\s+this\s+month)?|left\s+to\s+spend|budget|interest(?:\s+rate)?|apr|last\s+statement)\b|^(?:kontostand|verfügbar|dispo(?:kredit)?|kreditrahmen|mindestbetrag|ausgaben|solde|plafond|découvert|dépenses|échéance|saldo|disponible|límite|gastado|pago\s+mínimo|fecha\s+de\s+pago|残高|利用可能額|限度額|支払期日|最低支払|الرصيد|الحد\s+الائتماني|المبلغ\s+المستحق|تاريخ\s+الاستحقاق)"#)

    /// After the label, only its figure: an amount, a day, a currency's code, points. "BUDGET RENT A CAR" is a row.
    private static let figureWords: Set<String> = ["pts", "points", "punkte", "pkt", "kr", "円", "ر", "س", "د", "إ"]
    private static let monthStarts: Set<String> = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
                                                   "mär", "mai", "okt", "dez", "fév", "avr", "jui", "aoû", "déc", "ene", "abr", "ago", "dic"]
    static let currencyCodes = Set(Locale.commonISOCurrencyCodes)

    /// A list's count with its total ("3 active · £37.97 a month", "5 subscriptions · $64.20/mo"): on any page, never a row.
    private static let listTotal = try? NSRegularExpression(
        pattern: #"(?i)^\d+\s+(?:active|subscriptions?|services?|abonnements?|abos?|aktive?|activas?|actifs?|suscripciones?)\b"#)

    /// The tab bar: three labels or more, short and without figures, spread across the bottom of the screen. Never an item.
    static func isTabBar(_ line: VisualLine) -> Bool {
        line.maxY < 0.12 && line.parts.count >= 3
            && line.parts.allSatisfy { $0.text.count <= 16 && $0.text.split(separator: " ").count <= 2 && !$0.text.contains(where: \.isNumber) }
    }

    static func isListTotal(_ text: String) -> Bool {
        listTotal?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    static func isSummaryLine(_ text: String) -> Bool {
        let ns = text as NSString
        guard let label = summaryLabel?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return false }
        let rest = ns.substring(from: label.range.location + label.range.length)
        // A whole day after the label is a row's: "Spent · September 22" under a charge (R19), never "Spent in September".
        if rest.range(of: #"\p{L}{3,}\.?\s+\d{1,2}(?!\d)|\d{1,2}\.?\s+\p{L}{3,}"#, options: .regularExpression) != nil,
           datedDetail(text, now: Date(), calendar: .billing) != nil { return false }
        return rest.split(whereSeparator: { !$0.isLetter }).allSatisfy { word in
            let lower = word.lowercased()
            return figureWords.contains(lower) || currencyCodes.contains(String(word)) || monthStarts.contains(String(lower.prefix(3)))
        }
    }

    /// A logo's mark at a row's far left, beside the row's name: the initials in its circle ("N" before "Netflix", "PG" before
    /// "PureGym", "C+" before "Canal+"), or a glyph Vision read as a character or two ("Fo" for a fuel pump, "汀" for a cart).
    /// Never a word of the name. Two capitals that are not the name's ("DD" before "Direct Line") are the bank's code, and stay.
    static func withoutLogoMarks(_ observations: [TextObservation]) -> [TextObservation] {
        observations.filter { mark in
            let text = mark.text.trimmingCharacters(in: .whitespaces)
            // R18: a logo's own lettering beside the name it spells (the phone read "Spectrum" drawn small in the logo,
            // then "Spectrum"): the same letters on the same line, at most two thirds as tall. Never a name twice.
            // The measures first: comparing the letters of every pair of runs on a page is the slow part.
            if observations.contains(where: { name in
                mark.boundingBox.height <= name.boundingBox.height * 0.67
                    && abs(name.boundingBox.midY - mark.boundingBox.midY) < name.boundingBox.height && name != mark
                    && name.text.count >= 3 && name.text.lowercased().filter(\.isLetter) == text.lowercased().filter(\.isLetter)
                    && text.filter(\.isLetter).count >= 3
            }) { return false }
            // R20: or the start of it, drawn smaller just left of it ("Corner" in the logo beside "Corner Gym Plus").
            if observations.contains(where: { name in
                mark.boundingBox.height <= name.boundingBox.height * 0.8 && mark.boundingBox.maxX <= name.boundingBox.minX
                    && name.boundingBox.minX - mark.boundingBox.maxX < 0.08
                    && abs(name.boundingBox.midY - mark.boundingBox.midY) < name.boundingBox.height && name != mark
                    && text.filter(\.isLetter).count >= 4
                    && name.text.lowercased().filter(\.isLetter).hasPrefix(text.lowercased().filter(\.isLetter))
            }) { return false }
            // R16: an icon Vision read as a character or two ("41" for a knife and fork), drawn taller than the name just right
            // of it, wherever the row starts.
            if text.count <= 2, observations.contains(where: { name in
                // Centred on the row's name and its subline, a logo sits a little under the name (R17, "R" beside "Rent").
                abs(name.boundingBox.midY - mark.boundingBox.midY) < mark.boundingBox.height * 0.75
                    && name.boundingBox.minX - mark.boundingBox.maxX >= 0.02 && name.boundingBox.minX - mark.boundingBox.maxX < 0.12
                    && mark.boundingBox.height >= name.boundingBox.height * 1.3
                    && name != mark && name.text.filter(\.isLetter).count >= 3 && statementMoneyFigures(in: name.text).isEmpty
            }) { return false }
            // R20: a single letter just left of a name it begins ("a" beside "Amazon"), wherever the row starts: the logo's.
            if text.count == 1, let initial = text.lowercased().first, initial.isLetter, observations.contains(where: { name in
                name.boundingBox.minX - mark.boundingBox.maxX >= 0.02 && name.boundingBox.minX - mark.boundingBox.maxX < 0.12
                    && abs(name.boundingBox.midY - mark.boundingBox.midY) < max(mark.boundingBox.height, name.boundingBox.height) / 2
                    && name != mark && name.text.count >= 3 && name.text.lowercased().first == initial
            }) { return false }
            // One or two characters, or three with a "+" or "&" ("M&S"): "All" before "Money in" is a word, never a mark.
            let short = text.count <= 2 || text.count == 3 && text.contains(where: { "+&".contains($0) })
            let farLeft = mark.boundingBox.minX < 0.12, farRight = mark.boundingBox.minX > 0.85
            guard short, farLeft || farRight, text.count == 1 || text.allSatisfy({ $0.isLetter || "+&".contains($0) }) else { return true }
            let sameLine = observations.filter { other in
                other != mark && abs(other.boundingBox.midY - mark.boundingBox.midY) < max(mark.boundingBox.height, other.boundingBox.height)
            }
            // Right to left, the logo is at the far right and the name to its left.
            let rightToLeft = farRight && sameLine.contains { isRightToLeft($0.text) }
            guard farLeft || rightToLeft else { return true }
            let names = sameLine.filter { other in
                other.text.count > 2 && other.text.contains(where: \.isLetter)
                    && (farLeft ? other.boundingBox.minX > mark.boundingBox.maxX : other.boundingBox.maxX < mark.boundingBox.minX)
                    && statementMoneyFigures(in: other.text).isEmpty
            }
            let name = farLeft ? names.min { $0.boundingBox.minX < $1.boundingBox.minX } : names.max { $0.boundingBox.maxX < $1.boundingBox.maxX }
            guard let name else { return true }
            return !isLogoMark(text, beside: name.text)
        }
    }

    static func isRightToLeft(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) }
    }

    typealias FigureRun = (height: CGFloat, maxX: CGFloat, midY: CGFloat, signed: Bool, into: Bool)

    /// A row's figure: the rightmost run with an amount in it, its height, its right edge, and its sign.
    static func figureRun(of line: VisualLine) -> FigureRun? {
        guard let run = line.parts.filter({ !statementMoneyFigures(in: $0.text).isEmpty }).max(by: { $0.boundingBox.maxX < $1.boundingBox.maxX })
        else { return nil }
        let mark = moneyMark(of: run.text)
        return (run.boundingBox.height, run.boundingBox.maxX, run.boundingBox.midY, mark == .out || mark == .into, mark == .into)
    }

    /// A row's running balance under its amount, beside its subline ("Nov 22 · Recurring  $2,481.07"): unsigned,
    /// right-aligned and tight under the row's signed amount (`gap`, from the row's last line, within the figure's height).
    /// Never a charge. An unsigned figure further down, or under an unsigned amount, is the next row's.
    static func isBalance(_ line: VisualLine, under row: FigureRun?, gap: CGFloat) -> Bool {
        guard let row, row.signed, gap <= row.height, let figure = figureRun(of: line), !figure.signed else { return false }
        return abs(figure.maxX - row.maxX) <= 0.03
    }

    private static func isLogoMark(_ mark: String, beside name: String) -> Bool {
        let letters = mark.filter(\.isLetter)
        if mark.count == 1 { return true }
        // Initials and codes are capitals; a glyph read as letters is not ("Fo"), nor is one in another script ("白").
        if letters.contains(where: \.isLowercase) { return true }
        if letters.unicodeScalars.contains(where: { !$0.isASCII }), name.unicodeScalars.allSatisfy(\.isASCII) { return true }
        return isInitials(mark, of: name)
    }

    /// Whether the mark is the name's own initials: its first word's first letter, then a later capital of it (a later
    /// word's first letter, or a capital inside a word, "PureGym"), and its "+" where the name has one ("Canal+").
    private static func isInitials(_ mark: String, of name: String) -> Bool {
        if mark.contains("+"), !name.contains("+"), !name.lowercased().split(separator: " ").contains("plus") { return false }
        var starts: [Character] = []
        for word in name.split(separator: " ") {
            let camel = word.contains(where: \.isLowercase)
            for (index, character) in word.filter(\.isLetter).enumerated() where index == 0 || camel && character.isUppercase {
                starts.append(Character(character.uppercased()))
            }
        }
        let letters = Array(mark.filter(\.isLetter))
        guard let first = starts.first, letters.first == first else { return false }
        return letters.count == 1 || starts.dropFirst().contains(letters[1])
    }

    /// A middle dot between words, as Vision reads it ("Lastschrift・20.11.", "Kartenzahlung • 21.11."): one separator, "·".
    static func withMiddleDots(_ text: String) -> String {
        guard text.contains("・") || text.contains(" • ") else { return text }
        return text.replacingOccurrences(of: "・", with: "·").replacingOccurrences(of: " • ", with: " · ")
    }

    /// A bank's page read for its rows, in one pass: where its list starts (G9, `PageReading.listTop`), the money marks of
    /// the runs on lines that can be rows (from the list's start, never the account's labelled figures, a day's total or a
    /// figure drawn half again as tall as the rows', the balance), and the rows' usual amount height.
    static func pageRows(_ lines: [VisualLine], now: Date, calendar: Calendar, billsList: Bool = false)
        -> (marks: [MoneyMark?], height: CGFloat?, listTop: CGFloat?, towns: Set<String>) {
        let marked = lines.map { $0.parts.map { (run: $0, mark: moneyMark(of: $0.text)) } }
        let words = marked.map { runs in runs.filter { $0.mark == nil }.map(\.run.text).joined(separator: " ") }
        let isDay = words.map { !$0.isEmpty && dayOnlyLine($0, now: now, calendar: calendar) != nil }
        let towns = pageTowns(words)
        let start = listStart(lines, marked: marked, isDay: isDay, billsList: billsList)
        var runs: [(run: TextObservation, mark: MoneyMark?)] = []
        for index in (start ?? 0)..<lines.count where !isDay[index] && !isSummaryLine(lines[index].text) {
            // A running balance under a row's signed amount is no row's mark.
            if index > 0, marked[index].contains(where: { $0.mark == MoneyMark.none }),
               marked[index - 1].contains(where: { $0.mark == .out || $0.mark == .into }),
               isBalance(lines[index], under: figureRun(of: lines[index - 1]), gap: lines[index - 1].minY - lines[index].maxY) { continue }
            runs += marked[index]
        }
        let listTop = start.map { lines[$0].midY }
        let heights = runs.filter { $0.mark != nil }.map(\.run.boundingBox.height).sorted()
        guard !heights.isEmpty else { return (runs.map(\.mark), nil, listTop, towns) }
        let height = heights[heights.count / 2]
        return (runs.filter { $0.run.boundingBox.height <= height * 1.5 }.map(\.mark), height, listTop, towns)
    }

    /// G9 and G10: the line a bank's list starts at. Its heading or its rows' state starts it, unless that state is the row's
    /// above it ("Pending" under a row). A day starts it only under the account's furniture (a labelled figure, rule 1, or a
    /// figure half again as tall as the page's amounts, rule 2); with none, the lines above the first day are rows of a day
    /// scrolled off the screen, and nothing starts. A day under a priced row, nearer to it than to the line below, is that
    /// row's own ("Nov 15" under a payment); a day with its total beside it always heads rows. Nil: every line is kept.
    /// On a list of bills (R17) a day right under a name with no price ("DirecTV" over "August 3") is that row's own too.
    private static func listStart(_ lines: [VisualLine], marked: [[(run: TextObservation, mark: MoneyMark?)]], isDay: [Bool],
                                  billsList: Bool) -> Int? {
        let heights = marked.joined().filter { $0.mark != nil }.map(\.run.boundingBox.height).sorted()
        let usual = heights.isEmpty ? nil : heights[heights.count / 2]
        var furniture = false
        /// A line above that reads as a row (words and then an amount), or an amount marked as money out: the page may be a
        /// list scrolled past its first day, or one charge shown alone.
        var rowAbove = false
        for (index, line) in lines.enumerated() {
            let priced = marked[index].contains { $0.mark != nil }
            if let heading = listHeading(line) {
                if heading == .list || priced || !isUnderARow(index, in: lines, unpriced: billsList) { return index }
            } else if isDay[index], priced || !isUnderARow(index, in: lines, unpriced: billsList) {
                // R15: with no row above the first day (only a balance, a title, buttons), the list starts at the day.
                return furniture || !rowAbove ? index : nil
            }
            // Words and then an amount on one line, from the runs' marks already read (a run with a mark is one amount alone).
            let runs = marked[index].sorted { $0.run.boundingBox.minX < $1.run.boundingBox.minX }
            if !rowAbove, let last = runs.last, last.mark != nil,
               runs.dropLast().contains(where: { $0.mark == nil && $0.run.text.filter(\.isLetter).count >= 3 }) {
                rowAbove = true
            }
            if marked[index].contains(where: { $0.mark == .out }) { rowAbove = true }
            let oversized = usual.map { usual in marked[index].contains { $0.mark != nil && $0.run.boundingBox.height > usual * 1.5 } } ?? false
            if oversized || isSummaryLine(line.text) { furniture = true }
        }
        return nil
    }

    /// The list's own heading, its settled or unsettled rows' ("Posted", "Pending"), or its renewals still to come ("Upcoming").
    enum ListHeading { case list, settled, upcoming }

    /// G9: a heading a bank's list starts under, alone on its line: the list's own name, or its rows not yet settled or
    /// settled, in the app's languages.
    private static let listHeadings: Set<String> = [
        "transactions", "recent transactions", "latest transactions", "all transactions", "your transactions", "transaction history",
        "activity", "recent activity", "account activity", "card activity", "latest activity", "all activity",
        "umsätze", "letzte umsätze", "kontoumsätze", "buchungen", "transaktionen", "kontobewegungen",
        "opérations", "dernières opérations", "mouvements", "historique", "historique des opérations", "transactions récentes",
        "movimientos", "últimos movimientos", "transacciones", "actividad", "actividad reciente",
        "明細", "取引履歴", "入出金明細", "利用明細", "ご利用明細", "最近の取引",
        "العمليات", "المعاملات", "الحركات", "آخر العمليات", "سجل المعاملات", "آخر المعاملات"]
    private static let settledHeadings: Set<String> = [
        "pending", "processing", "posted", "completed", "cleared", "authorized", "authorised",
        "pending transactions", "posted transactions", "paid", "paid this month", "recently paid", "paid recently",
        "vorgemerkt", "gebucht", "ausstehend", "in bearbeitung",
        "en attente", "en cours", "comptabilisé", "comptabilisées", "comptabilisés", "effectuées",
        "pendiente", "pendientes", "en proceso", "procesando", "contabilizado", "contabilizados",
        "保留中", "処理中", "確定済み", "未確定",
        "معلقة", "قيد المعالجة", "مكتملة"]
    private static let upcomingHeadings: Set<String> = [
        "upcoming", "scheduled", "coming up", "upcoming payments", "geplant", "anstehend", "à venir", "prochainement",
        "próximos", "programados", "próximamente", "予定", "今後の支払い", "قادمة", "القادمة", "예정", "예정된 결제", "다가오는 결제"]

    static func listHeading(_ text: String) -> ListHeading? {
        let key = text.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":"))).lowercased()
        return listHeadings.contains(key) ? .list : settledHeadings.contains(key) ? .settled : upcomingHeadings.contains(key) ? .upcoming : nil
    }

    /// The heading a line is, read whole, or (G11) by its first run when the rest are a link or two well to its right
    /// ("Recent activity    Show all", "Transactions    Filter", "Umsätze    Suchen"): a few short words, no figures.
    static func listHeading(_ line: VisualLine) -> ListHeading? {
        if let heading = listHeading(line.text) { return heading }
        guard (2...3).contains(line.parts.count) else { return nil }
        let parts = line.parts.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        guard let first = parts.first, let last = parts.last else { return nil }
        // Words only: a chevron read as "•" or "›" beside "See all" is part of the link (R20).
        func isLink(_ part: TextObservation) -> Bool {
            part.text.count <= 16 && part.text.split(separator: " ").filter { $0.contains(where: \.isLetter) }.count <= 2
                && !part.text.contains(where: \.isNumber)
        }
        if listHeading(first.text) == .list, parts[1].boundingBox.minX - first.boundingBox.maxX >= 0.15, parts.dropFirst().allSatisfy(isLink) {
            return .list
        }
        // G11b: right to left, the heading at the right and its link well to its left ("عرض الكل    العمليات").
        let rightToLeft = last.text.unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) }
        if rightToLeft, listHeading(last.text) == .list, last.boundingBox.minX - parts[parts.count - 2].boundingBox.maxX >= 0.2,
           parts.dropLast().allSatisfy(isLink) {
            return .list
        }
        return nil
    }

    /// A day or a state alone under a priced row, nearer to it than to the line below ("Nov 15" under "Last payment
    /// $300.00", "Yesterday" under a row's town): that row's own, not where a list starts.
    private static func isUnderARow(_ index: Int, in lines: [VisualLine], unpriced: Bool = false) -> Bool {
        let line = lines[index]
        let below = index + 1 < lines.count ? line.minY - lines[index + 1].maxY : .greatestFiniteMagnitude
        var upper = line
        for above in lines[max(0, index - 2)..<index].reversed() {
            let gap = above.minY - upper.maxY
            guard gap <= 0.085, !(below + 0.006 < gap) else { return false }
            // A row: a priced line with a name, not the account's figures side by side.
            if !statementMoneyFigures(in: above.text).isEmpty || unpriced && upper == line,
               above.parts.contains(where: { $0.text.filter(\.isLetter).count >= 3 && statementMoneyFigures(in: $0.text).isEmpty }) { return true }
            upper = above
        }
        return false
    }

    /// R19: two cards side by side ("Próximos recibos": a card for each charge, two to a row) are read one after the
    /// other, the left card's lines and then the right's, never across both. A block of three lines or more, each of two
    /// runs set apart, the left runs starting together and the right runs starting together, and each side holding a name
    /// and an amount. The right card is laid under the left one, and what was under them moves down to make room.
    static func withCardsSideBySide(_ observations: [TextObservation], lines: [VisualLine]) -> [TextObservation] {
        let pair = { (line: VisualLine) -> (left: TextObservation, right: TextObservation)? in
            let parts = line.parts.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            guard parts.count == 2, parts[1].boundingBox.minX - parts[0].boundingBox.maxX >= 0.04 else { return nil }
            return (parts[0], parts[1])
        }
        // A name first, then an amount: a column of amounts has no name and is passed over without reading its figures.
        let card = { (runs: [TextObservation]) in
            runs.contains { $0.text.filter(\.isLetter).count >= 3 && statementMoneyFigures(in: $0.text).isEmpty }
                && runs.contains { $0.text.contains(where: \.isNumber) && !statementMoneyFigures(in: $0.text).isEmpty }
        }
        var index = 0
        while index < lines.count {
            guard let first = pair(lines[index]) else { index += 1; continue }
            var block = [lines[index]]
            while index + block.count < lines.count, let next = pair(lines[index + block.count]),
                  abs(next.left.boundingBox.minX - first.left.boundingBox.minX) <= 0.03,
                  abs(next.right.boundingBox.minX - first.right.boundingBox.minX) <= 0.03,
                  (block.last?.minY ?? 0) - lines[index + block.count].maxY <= 0.04 {
                block.append(lines[index + block.count])
            }
            let lefts = block.compactMap { pair($0)?.left }, rights = block.compactMap { pair($0)?.right }
            guard block.count >= 3, card(rights), card(lefts), let top = block.first?.maxY, let bottom = block.last?.minY else {
                index += block.count
                continue
            }
            let drop = top - bottom + 0.02, shift = first.right.boundingBox.minX - first.left.boundingBox.minX
            return observations.map { run in
                var box = run.boundingBox
                if rights.contains(run) {
                    box = box.offsetBy(dx: -shift, dy: -drop)
                } else if box.midY < bottom {
                    box = box.offsetBy(dx: 0, dy: -drop)
                }
                return TextObservation(text: run.text, boundingBox: box)
            }
        }
        return observations
    }

    /// The services a row's name is matched against: the built-in merchants and the app's catalog.
    static func serviceCatalog() -> MerchantCatalog {
        MerchantCatalog.builtin.extending(with: CatalogData.entries.map { ($0.name, $0.category.displayName, $0.cancellationURL) })
    }

    /// Parses multiple screenshots (e.g. a scrolled Apple Subscriptions list) and merges duplicates.
    static func parse(pages: [[TextObservation]],
                      defaultCurrency: String,
                      now: Date = Date(),
                      calendar: Calendar = .billing,
                      rates: CurrencyRates = .fallback) -> [DetectedItem] {
        let catalog = serviceCatalog()
        var merged: [DetectedItem] = []
        for page in pages {
            let items = parseSinglePage(page, catalog: catalog, defaultCurrency: defaultCurrency, now: now, calendar: calendar)
            for item in items {
                merge(item, into: &merged)
            }
        }
        return sortedItems(merged, defaultCurrency: defaultCurrency, rates: rates)
    }

    /// Convenience helper for parsing plain top-to-bottom OCR lines (useful in tests and fallback paths).
    static func parse(lines: [String],
                      defaultCurrency: String,
                      now: Date = Date(),
                      calendar: Calendar = .billing,
                      rates: CurrencyRates = .fallback) -> [DetectedItem] {
        let count = max(lines.count, 1)
        let step = min(0.042, 0.85 / CGFloat(count))
        let observations = lines.enumerated().map { idx, text in
            let y = 0.92 - CGFloat(idx) * step
            return TextObservation(text: text, boundingBox: CGRect(x: 0.08, y: max(0.02, y), width: 0.84, height: min(0.024, step * 0.65)))
        }
        return parse(pages: [observations], defaultCurrency: defaultCurrency, now: now, calendar: calendar, rates: rates)
    }


    /// The rows in the order the review shows them: running before ended, then by what they cost a year, then by name.
    static func sortedItems(_ items: [DetectedItem], defaultCurrency: String, rates: CurrencyRates = .fallback) -> [DetectedItem] {
        items.sorted { lhs, rhs in
            if lhs.isCancelled != rhs.isCancelled { return !lhs.isCancelled }
            let lRaw = (lhs.amount ?? 0) * ProvenSubscription.periodsPerYear(lhs.frequency)
            let rRaw = (rhs.amount ?? 0) * ProvenSubscription.periodsPerYear(rhs.frequency)
            let lCost = rates.convert(lRaw, from: lhs.currency, to: defaultCurrency) ?? 0
            let rCost = rates.convert(rRaw, from: rhs.currency, to: defaultCurrency) ?? 0
            if lCost != rCost { return lCost > rCost }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}
