import CoreGraphics
import Foundation

/// R1: a bank feed's rows, anchored on its amounts (`ScreenshotParser`). Real apps do not keep a row's parts on one line:
/// an amount is centred against a name and its subline, a running balance or a date sits under the amount, a day's band is
/// as near the row above as the row below. So a feed is read by its amounts first. The list's amounts share an edge (their
/// right edges, or left edges right to left); each amount in that column anchors a row and owns the text around it, from
/// its name's line down to the next row's name, cut at any day header or heading between them. The row is
/// then laid out again as its name's line holding its amount, with its sublines tight under it, and day headers and
/// headings between the rows, so the rules about names, repeats, bills, money marks and dates read a row, not a line.
/// Statements (a table, or rows that start with a day and end in bare amounts) and Apple's screens are read as before.
extension ScreenshotParser {

    /// An amount on the page: its run, the edge it shares with the list's other amounts, and its sign.
    private struct FeedAmount {
        let line: Int
        /// The run's place: its line, then its place on the line.
        let id: Int
        let run: TextObservation
        let edge: CGFloat
        let signed: Bool
        let into: Bool
    }

    /// The feed's lines laid out again by its rows, or nil when the page is not a feed of two amounts or more in a column
    /// (a page of whole-width lines, as `parse(lines:)` gives, has no columns to read).
    static func assembleFeed(_ lines: [VisualLine], defaultCurrency: String, now: Date, calendar: Calendar) -> [VisualLine]? {
        let top = page.listTop
        let before = lines.filter { line in top.map { line.midY > $0 + 0.0001 } ?? false }
        let list = lines.filter { line in top.map { line.midY <= $0 + 0.0001 } ?? true }
        guard list.count >= 2 else { return nil }
        // A list that writes no money's mark at all ("26.00", "+12.00"): there a run that is one bare amount is an amount (R15).
        let bare = !list.contains { $0.parts.contains { !statementMoneyFigures(in: $0.text).isEmpty } }
            && list.flatMap(\.parts).filter { bareAmountRange($0.text) != nil }.count >= 2
        let figuresIn = { (text: String) in feedFigures(in: text, bare: bare) }
        let priced = list.filter { $0.parts.contains { !figuresIn($0.text).isEmpty } }
        guard priced.filter({ $0.parts.count == 1 && $0.parts[0].boundingBox.width > 0.7 }).count * 2 < priced.count else { return nil }
        let rightToLeft = list.filter { isRightToLeft($0.text) }.count * 2 > list.count

        // Where names start (end, right to left): the usual edge of the runs with words.
        let wordEdges = list.flatMap(\.parts).filter { $0.text.filter(\.isLetter).count >= 3 && figuresIn($0.text).isEmpty }
            .map { rightToLeft ? $0.boundingBox.maxX : $0.boundingBox.minX }.sorted()
        let nameEdge = wordEdges.isEmpty ? nil : wordEdges[wordEdges.count / 2]

        // 4. Headings, the account's labelled figures, and a line that is only a day where it heads rows: at the list's
        // edge, or nearer the line below than the line above. A day with a figure beside it waits: its figure may hang
        // under an amount (a second currency beside a row's day), or be the day's total.
        var isHeader = [Bool](repeating: false, count: list.count)
        var dayWithFigure = Set<Int>()
        for (index, line) in list.enumerated() {
            // An account's number heads the account's own lines (R17): no row's band runs across it.
            if listHeading(line) != nil || isSummaryLine(line.text) || isButtonRow(line) || isAccountNumber(line.text) || isNavigationBar(line) {
                isHeader[index] = true
                continue
            }
            let words = line.parts.filter { figuresIn($0.text).isEmpty }.map(\.text).joined(separator: " ")
            guard !words.isEmpty, dayOnlyLine(words, now: now, calendar: calendar) != nil else { continue }
            let above = index > 0 ? list[index - 1].minY - line.maxY : .greatestFiniteMagnitude
            let below = index + 1 < list.count ? line.minY - list[index + 1].maxY : .greatestFiniteMagnitude
            let atEdge = nameEdge.map { edge in
                rightToLeft ? (line.parts.map(\.boundingBox.maxX).max() ?? 0) > edge + 0.05
                    : (line.parts.map(\.boundingBox.minX).min() ?? 1) < edge - 0.05
            } ?? false
            if line.parts.contains(where: { !figuresIn($0.text).isEmpty }) { dayWithFigure.insert(index) }
            isHeader[index] = atEdge || below + 0.006 < above
        }

        // 1. The amount column: the narrow band where most amounts end (ties go to the side amounts end on).
        var amounts: [FeedAmount] = []
        for (index, line) in list.enumerated() where !isHeader[index] {
            for (place, run) in line.parts.enumerated() {
                guard let found = amountAtEdge(of: run, rightToLeft: rightToLeft, bare: bare) else { continue }
                amounts.append(FeedAmount(line: index, id: index * 1000 + place, run: run, edge: found.edge, signed: found.signed, into: found.into))
            }
        }
        guard let column = densestEdge(amounts.map(\.edge), rightToLeft: rightToLeft) else { return nil }
        let inColumn = amounts.filter { abs($0.edge - column) <= 0.03 }
        var hanging = Set<Int>()

        // 2. What hangs under an amount: a figure tight under it, smaller or unsigned under a signed one (a running balance,
        // a second currency), is never a price; nor are points or a percentage there; a date there is the row's date.
        var anchors: [FeedAmount] = []
        for amount in inColumn.sorted(by: { $0.run.boundingBox.midY > $1.run.boundingBox.midY }) where !hanging.contains(amount.id) {
            if let above = anchors.last, isTightUnder(amount.run, above.run),
               amount.run.boundingBox.height < above.run.boundingBox.height * 0.85 || (!amount.signed && above.signed) {
                hanging.insert(amount.id)
                continue
            }
            anchors.append(amount)
        }
        // A page that prints a balance under its amounts: there a figure alone on its line is a balance whose row's own
        // amount went unread, never that row's price.
        if inColumn.contains(where: { hanging.contains($0.id) && !$0.signed }) {
            anchors.removeAll { anchor in
                !list[anchor.line].parts.contains { $0.text.filter(\.isLetter).count >= 2 && figuresIn($0.text).isEmpty }
            }
        }
        // A day with a figure whose figure hangs under no amount is a day's header with its total.
        for index in dayWithFigure where !isHeader[index] {
            let figures = anchors.filter { $0.line == index }
            if !figures.isEmpty, figures.allSatisfy({ figure in !anchors.contains { isTightUnder(figure.run, $0.run) && $0.id != figure.id } }) {
                isHeader[index] = true
                anchors.removeAll { $0.line == index }
            }
        }
        guard anchors.count >= 2 else { return nil }
        let anchorIDs = Set(anchors.map(\.id))
        var hangingDates: [Int: [TextObservation]] = [:]
        /// R20 (e): how often, under the amount ("Monthly", "Yearly", "JÄHRLICH"): the row's period, never dropped.
        var hangingPeriods: [Int: [TextObservation]] = [:]
        for (index, line) in list.enumerated() where !isHeader[index] {
            for (place, run) in line.parts.enumerated() where !hanging.contains(index * 1000 + place) && !anchorIDs.contains(index * 1000 + place) {
                let edge = rightToLeft ? run.boundingBox.minX : run.boundingBox.maxX
                guard abs(edge - column) <= 0.03, run.text.count <= 14,
                      let owner = anchors.firstIndex(where: { isTightUnder(run, $0.run) }) else { continue }
                hanging.insert(index * 1000 + place)
                if dayOnlyLine(run.text, now: now, calendar: calendar) != nil {
                    hangingDates[owner, default: []].append(run)
                } else if extractFrequency(in: run.text.lowercased()) != nil || saysItNeverHappened(run.text) || isOneTime(run.text) {
                    // A state under the amount ("Expired", "One-time") is kept too: it keeps the row out or unticked.
                    hangingPeriods[owner, default: []].append(run)
                }
            }
        }

        // 3. Each row's band: from its name's line down to the next row's name or a header. The name's line is the top of
        // the lines tight above the amount's own (an amount centred against a name and its subline is read with the
        // subline), or, for an amount alone on its line, the line with words tight against it. A line far under the rest
        // of a band (a tab bar, a footer) is in no row.
        let hasWords: (Int) -> Bool = { index in
            list[index].parts.enumerated().contains { place, run in
                !hanging.contains(index * 1000 + place) && !anchorIDs.contains(index * 1000 + place) && run.text.filter(\.isLetter).count >= 2
            }
        }
        let wordHeight: (Int) -> CGFloat = { index in
            list[index].parts.filter { $0.text.filter(\.isLetter).count >= 2 }.map(\.boundingBox.height).max() ?? 0
        }
        let anchorLines = Set(anchors.map(\.line))
        let namesTheRow: (Int, CGFloat) -> Bool = { index, amountHeight in
            list[index].parts.enumerated().contains { place, run in
                let id = index * 1000 + place
                guard !hanging.contains(id), !anchorIDs.contains(id), run.boundingBox.height >= amountHeight * 0.85,
                      run.text.filter(\.isLetter).count >= 3, figuresIn(run.text).isEmpty else { return false }
                return !isSublineWords(run.text, now: now, calendar: calendar)
            }
        }
        let tight: (Int, Int) -> Bool = { upper, lower in
            list[upper].minY - list[lower].maxY <= max(list[upper].height, list[lower].height) * 0.6
        }
        /// On a list of bills, a name a little apart above the amount's own line (within two and a half lines): a bill's
        /// name over its "Due 01/10/26  $59.98" (R17), never over a line with a name of its own, however short ("E.ON", R19).
        let hasAName: (Int) -> Bool = { index in
            list[index].parts.contains { run in
                run.text.filter(\.isLetter).count >= 3 && figuresIn(run.text).isEmpty && !isSublineWords(run.text, now: now, calendar: calendar)
                    && extractDateInfo(in: run.text.lowercased(), now: now, calendar: calendar).date == nil
            }
        }
        let near: (Int, Int) -> Bool = { upper, lower in
            list[upper].minY - list[lower].maxY <= max(list[upper].height, list[lower].height) * 2.5
        }
        var nameLines: [Int] = []
        /// A descriptor in capitals that wraps onto the lines tight under its name's line ("CHECKCARD 1120 TRADER" over "JOE S
        /// #552 AUSTIN TX"), wherever its amount sits: those lines are the rest of the name, not sublines. Never a day, the
        /// bank's kind of payment, or a line of fewer than five letters ("DD", a phone number and its state).
        var wraps: [Int: [Int]] = [:]
        let continues: (Int) -> Bool = { index in
            let letters = list[index].parts.enumerated().filter { !anchorIDs.contains(index * 1000 + $0.offset) }
                .flatMap { $0.element.text.filter(\.isLetter) }
            return letters.count >= 5 && letters.allSatisfy(\.isUppercase) && !isRowLabel(list[index].text.lowercased())
                && dayOnlyLine(list[index].text, now: now, calendar: calendar) == nil
        }
        for anchor in anchors {
            let free: (Int) -> Bool = { index in
                list.indices.contains(index) && !isHeader[index] && !anchorLines.contains(index) && hasWords(index) && !nameLines.contains(index)
            }
            var name = anchor.line
            if hasWords(anchor.line) {
                // Up the lines tight above, to the line that names the row (R16): a line of a name as tall as the amount
                // stops the climb; a row's day, time, place, state or kind under its name does not.
                while !namesTheRow(name, anchor.run.boundingBox.height), free(name - 1),
                      tight(name - 1, name) || page.billsList && name == anchor.line && !hasAName(name) && near(name - 1, name)
                        && namesTheRow(name - 1, anchor.run.boundingBox.height) {
                    name -= 1
                }
            } else {
                let neighbours = [anchor.line - 1, anchor.line + 1].filter { free($0) && tight(min($0, anchor.line), max($0, anchor.line)) }
                if let best = neighbours.max(by: { wordHeight($0) < wordHeight($1) }) { name = best }
            }
            let chosen = nameLines.contains(name) ? anchor.line : name
            if continues(chosen) {
                var rest: [Int] = []
                var index = chosen + 1
                while list.indices.contains(index), !isHeader[index], index == anchor.line || !anchorLines.contains(index),
                      tight(index - 1, index), continues(index) {
                    rest.append(index)
                    index += 1
                }
                wraps[nameLines.count] = rest
            }
            nameLines.append(chosen)
        }
        var owner = [Int?](repeating: nil, count: list.count)
        let order = anchors.indices.sorted { nameLines[$0] < nameLines[$1] }
        for (position, k) in order.enumerated() {
            let end = position + 1 < order.count ? nameLines[order[position + 1]] : list.count
            var last = nameLines[k]
            for index in nameLines[k]..<end {
                if isHeader[index] { break }
                if index > nameLines[k], list[last].minY - list[index].maxY > max(list[nameLines[k]].height * 2.5, 0.03) { break }
                owner[index] = k
                last = index
            }
        }

        // The page in reading order: headers and loose lines where they were, each row at its name's line.
        enum Piece { case line([TextObservation]), row(Int) }
        var pieces: [(y: CGFloat, piece: Piece, header: Bool)] = []
        for (index, line) in list.enumerated() where owner[index] == nil {
            var runs = line.parts.enumerated().filter { !hanging.contains(index * 1000 + $0.offset) && !anchorIDs.contains(index * 1000 + $0.offset) }
                .map(\.element)
            // R15: an amount in no row of the list is a row only when its line reads as one, words and then the amount at
            // the line's end ("City Council Tax  £175.00" on a card drawn larger than the list). A figure alone ("£100" on a
            // chart's axis), or before words ("£136.90  Manage Space", a pot's balance), is no price.
            let ordered = runs.sorted { rightToLeft ? $0.boundingBox.maxX > $1.boundingBox.maxX : $0.boundingBox.minX < $1.boundingBox.minX }
            let rowShaped = ordered.count >= 2 && !figuresIn(ordered[ordered.count - 1].text).isEmpty
                && ordered.dropLast().contains { $0.text.filter(\.isLetter).count >= 3 && figuresIn($0.text).isEmpty }
            if !isHeader[index], !rowShaped { runs = runs.map(withoutFigures).filter { !$0.text.isEmpty } }
            pieces.append((line.midY, .line(runs), isHeader[index]))
        }
        for k in anchors.indices { pieces.append((list[nameLines[k]].maxY + 0.0005, .row(k), false)) }
        pieces.sort { $0.y > $1.y }

        // Laid out again, top to bottom: a row's sublines tight under its name's line, a header tight over the rows it heads.
        var laid: [VisualLine] = []
        var cursor = (top ?? 1) - 0.002
        var afterHeader = false
        func place(_ runs: [TextObservation], gap: CGFloat) {
            guard !runs.isEmpty else { return }
            cursor -= gap
            let height: CGFloat = 0.008
            let parts = runs.sorted { $0.boundingBox.minX < $1.boundingBox.minX }.map {
                TextObservation(text: $0.text, boundingBox: CGRect(x: $0.boundingBox.minX, y: cursor - height, width: $0.boundingBox.width, height: height))
            }
            laid.append(VisualLine(text: parts.map(\.text).joined(separator: "  "), parts: parts, minY: cursor - height, maxY: cursor,
                                   midY: cursor - height / 2, height: height))
            cursor -= height
        }
        for (_, piece, header) in pieces {
            switch piece {
            case .line(let runs):
                // A header tight over what it heads (another header too); a line in no row far from every row.
                place(runs, gap: afterHeader ? 0.003 : (header ? 0.03 : 0.1))
                afterHeader = header
            case .row(let k):
                // Every run of the band but the amounts and what hangs under them, its figures taken out: a figure in a row's
                // words is never its price.
                let runs = list.indices.filter { owner[$0] == k }.flatMap { index in
                    list[index].parts.enumerated().filter { !hanging.contains(index * 1000 + $0.offset) && !anchorIDs.contains(index * 1000 + $0.offset) }
                        .map { (run: withoutFigures($0.element), line: index) }
                }.filter { !$0.run.text.isEmpty }
                guard let row = rowLines(anchor: anchors[k], nameLine: nameLines[k], wraps: wraps[k] ?? [], runs: runs,
                                         dates: hangingDates[k] ?? [], periods: hangingPeriods[k] ?? [],
                                         rightToLeft: rightToLeft, defaultCurrency: defaultCurrency, now: now, calendar: calendar) else { continue }
                place(row.name, gap: afterHeader ? 0.003 : 0.03)
                for subline in row.sublines { place(subline, gap: 0.003) }
                afterHeader = false
            }
        }
        return before + laid
    }

    /// The words of a row's subline, never its name: its day ("14.09.26 • Ausgang", "Due in 2 days"), its time ("16:30 · Becky"),
    /// the bank's kind of payment, its state or direction, or the bank filing it as a subscription. (Where it was is not one:
    /// "MONOPRIX PARIS 15" names the shop with its town.)
    private static func isSublineWords(_ text: String, now: Date, calendar: Calendar) -> Bool {
        let lower = text.lowercased()
        return dayOnlyLine(text, now: now, calendar: calendar) != nil || datedDetail(text, now: now, calendar: calendar) != nil
            || daysFromNow(text, now: now, calendar: calendar) != nil || startsWithTimeOfDay(text) || isRowLabel(lower) || filesAsSubscription(text)
            || isRowDetail(text) || !looksLikeAName(text, scripts: page.scripts)
    }

    /// A row's name's line (holding its amount) and its sublines, or nil for a row not taken (money in, a payment to a card,
    /// a transfer in): its whole band goes with it, and nothing in it passes to a neighbour.
    private static func rowLines(anchor: FeedAmount, nameLine: Int, wraps: [Int], runs: [(run: TextObservation, line: Int)],
                                 dates: [TextObservation], periods: [TextObservation],
                                 rightToLeft: Bool, defaultCurrency: String, now: Date, calendar: Calendar)
        -> (name: [TextObservation], sublines: [[TextObservation]])? {
        // R20: the amount's own line holding an account's masked number ("Credit card ...2110  $500.99") is an account's tile.
        if runs.contains(where: { $0.line == anchor.line && isAccountLine($0.run.text) }) || isAccountLine(anchor.run.text) { return nil }
        let words = runs.filter { $0.run.text.filter(\.isLetter).count >= 1 || $0.run.text.contains(where: \.isNumber) }
        // A logo's mark or glyph at the logo's place, beside the names, is neither the name nor a subline.
        let named = words.filter { $0.run.text.count > 3 }
        let column = rightToLeft ? named.map(\.run.boundingBox.maxX).max() : named.map(\.run.boundingBox.minX).min()
        let marked = words.filter { word in
            guard word.run.text.count <= 3, let column else { return true }
            return rightToLeft ? word.run.boundingBox.minX < column : word.run.boundingBox.maxX > column
        }
        // 5. A day under the amount, or among the row's sublines beside a pill or a status ("Entertainment  Nov 22"), is the
        // row's own: it is the first subline, alone on its line, where the row's day is read.
        let subDays: [TextObservation] = marked.filter { $0.line != nameLine && dayOnlyLine($0.run.text, now: now, calendar: calendar) != nil }
            .map(\.run)
        let real = marked.filter { word in !(word.line != nameLine && subDays.contains(word.run)) }
        // The name's line, with the rest of a wrapped descriptor read after it as one run. A name read twice on its line (the
        // logo's lettering beside it, "NORTH LANE  North Lane") is read once (R15).
        let letters = { (run: TextObservation) in run.text.lowercased().filter(\.isLetter) }
        let ownRuns = real.filter { $0.line == nameLine }.map(\.run).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        let own = ownRuns.enumerated().filter { place, run in
            letters(run).count < 3 || !ownRuns[(place + 1)...].contains { letters($0) == letters(run) }
        }.map(\.element)
        let rest = wraps.flatMap { line in real.filter { $0.line == line }.map(\.run).sorted { $0.boundingBox.minX < $1.boundingBox.minX } }
        let joined: [TextObservation] = rest.isEmpty || own.isEmpty ? own
            : [TextObservation(text: (own + rest).map(\.text).joined(separator: " "), boundingBox: own[0].boundingBox)]
        let name: [TextObservation] = joined + [anchor.run]
        guard name.count >= 2 || anchor.run.text.contains(where: \.isLetter) else { return nil }
        let text = name.sorted { $0.boundingBox.minX < $1.boundingBox.minX }.map(\.text).joined(separator: "  ")
        let price = extractPriceAndFrequency(in: text, defaultCurrency: defaultCurrency, bankRow: true).price
        if anchor.into || isIncomeOrTransfer(text.lowercased()) || price.map({ isMoneyInByMarks(text, at: $0.range) }) == true { return nil }
        let sublines = Dictionary(grouping: real.filter { $0.line != nameLine && !wraps.contains($0.line) }, by: \.line).sorted { $0.key < $1.key }.map { $0.value.map(\.run) }
        // R15 E5: money in, named on the row or under it ("Early Pay ACH from FEDEX", "Match as refund of Dec 23").
        let nameWords = joined.map(\.text).joined(separator: " ")
        if isMoneyIn(name: nameWords, sublines: sublines.map { $0.map(\.text).joined(separator: " ") }) { return nil }
        // How often and a state come right under the name, before a link or a note can end the row (R20).
        return (name, (dates + subDays).prefix(1).map { [$0] } + periods.map { [$0] } + sublines)
    }

    /// The edge of an amount that ends its run (begins it, right to left): the run's figure with nothing after it but a
    /// chevron or a credit's mark, and whether it carries a sign. The edge is the figure's own, read from where it sits in
    /// the run.
    private static func amountAtEdge(of run: TextObservation, rightToLeft: Bool, bare: Bool) -> (edge: CGFloat, signed: Bool, into: Bool)? {
        let figures = feedFigures(in: run.text, bare: bare)
        guard let last = figures.last else { return nil }
        let ns = run.text as NSString
        let end = last.range.location + last.range.length
        let after = ns.substring(from: end)
        let lead = ns.substring(to: last.range.location).trimmingCharacters(in: .whitespaces)
        if rightToLeft {
            guard lead.filter(\.isLetter).count <= 3 || run.text.filter(\.isLetter).count <= 3 else { return nil }
            return (run.boundingBox.minX, !isUnmarked(run.text, at: last.range), ns.substring(to: last.range.location).hasSuffix("+") || after.contains("+"))
        }
        guard after.trimmingCharacters(in: CharacterSet(charactersIn: " ›>»-−+)CRDcrd")).isEmpty else { return nil }
        let share = CGFloat(end) / CGFloat(max(ns.length, 1))
        return (run.boundingBox.minX + run.boundingBox.width * share, !isUnmarked(run.text, at: last.range),
                ns.substring(to: last.range.location).hasSuffix("+"))
    }

    /// The edge most amounts share: the middle of the largest crowd of them within a narrow band, the one nearer the side
    /// amounts end on (the right, or the left right to left) when two crowds are as large.
    private static func densestEdge(_ edges: [CGFloat], rightToLeft: Bool) -> CGFloat? {
        let sorted = rightToLeft ? edges.sorted(by: >) : edges.sorted()
        var best: [CGFloat] = []
        for (start, edge) in sorted.enumerated() {
            let window = sorted[start...].prefix { abs($0 - edge) <= 0.05 }
            if window.count >= best.count { best = Array(window) }
        }
        return best.isEmpty ? nil : best[best.count / 2]
    }

    /// A run's money figures, or on a list that writes no money's mark (`bare`), its one bare amount.
    private static func feedFigures(in text: String, bare: Bool) -> [(money: ReceiptTextAnalyzer.Money, range: NSRange)] {
        let figures = statementMoneyFigures(in: text)
        guard figures.isEmpty, bare, let range = bareAmountRange(text) else { return figures }
        let digits = (text as NSString).substring(with: range).filter { $0.isNumber || $0 == "." || $0 == "," }
        let decimal = digits.count >= 3 ? String(digits.dropLast(3)).filter(\.isNumber) + "." + String(digits.suffix(2)) : digits
        guard let amount = Decimal(string: decimal) else { return [] }
        return [(ReceiptTextAnalyzer.Money(amount: amount, currency: nil), range)]
    }

    /// A run with its money figures taken out ("19 Nov, 18:02 · $20.00" is "19 Nov, 18:02 ·").
    private static func withoutFigures(_ run: TextObservation) -> TextObservation {
        let figures = statementMoneyFigures(in: run.text)
        guard !figures.isEmpty else { return run }
        var text = run.text as NSString
        for figure in figures.reversed() { text = text.replacingCharacters(in: figure.range, with: " ") as NSString }
        let kept = (text as String).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-−–+·•")))
        return TextObservation(text: kept, boundingBox: run.boundingBox)
    }

    /// Whether a run sits tight under another: below it, within about half its height.
    private static func isTightUnder(_ run: TextObservation, _ above: TextObservation) -> Bool {
        let gap = above.boundingBox.minY - run.boundingBox.maxY
        return gap >= -above.boundingBox.height * 0.3 && gap <= max(above.boundingBox.height * 0.6, 0.006)
    }
}
