import Foundation

/// The shapes of a bank's lines (`ScreenshotParser`): a place under a row, a price line that names something else, a
/// running balance under each row, a balance's label under its figure, and how often charges come from the days between them.
extension ScreenshotParser {
    /// A line of where, under a row: "Los Gatos, CA", "Brampton, ON", "London, UK". Never a new item.
    static func isPlaceLine(_ text: String) -> Bool {
        guard let comma = text.lastIndex(of: ","), text[..<comma].contains(where: \.isLetter),
              !text[..<comma].contains(where: \.isNumber) else { return false }
        let tail = text[text.index(after: comma)...].trimmingCharacters(in: .whitespaces)
        return regionCodes.contains(tail) || countries.contains(tail.lowercased())
    }

    /// A line whose price comes with a name of its own that could not be read: its price belongs to it, never to the
    /// row above ("RECURRING PAYMENT … $40.00" under a page title).
    static func priceLineNamesSomethingElse(_ text: String, price: PriceMatch) -> Bool {
        let ns = text as NSString
        let end = price.latestRange.location + price.latestRange.length
        let rest = ns.replacingCharacters(in: NSRange(location: price.earliestRange.location, length: end - price.earliestRange.location),
                                          with: " ")
        let lower = rest.lowercased().trimmingCharacters(in: .whitespaces)
        guard extractFrequency(in: lower) == nil, !isRowLabel(lower), !startsWithDateOrBillingKeyword(lower),
              let cleaned = cleanCandidateServiceName(rest) else { return false }
        return cleaned.name.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }.count >= 2
    }

    /// T1: a table row's words that wrap onto the line under it ("CHECKCARD 1120" over "TRADER JOE S #552"): a line with
    /// no figure and no day, right under the row (or under the rest of it), starting right of the row's first column and
    /// ending left of its figures. Never a section's heading.
    static func wrapsDescription(_ line: VisualLine, under row: VisualLine, above: VisualLine, figuresMinX: CGFloat,
                                 now: Date, calendar: Calendar) -> Bool {
        guard line.text.contains(where: \.isLetter), ReceiptTextAnalyzer.moneyFigures(in: line.text).isEmpty,
              above.minY - line.maxY <= above.height,
              let start = line.parts.map(\.boundingBox.minX).min(), let rowStart = row.parts.map(\.boundingBox.minX).min(),
              let end = line.parts.map(\.boundingBox.maxX).max(), start > rowStart + 0.02, end < figuresMinX,
              stripLeadingDate(from: line.text, now: now, calendar: calendar).date == nil else { return false }
        return sectionFlow(line.text) == nil
    }

    /// A page that prints a running balance under each row's amount ("NETFLIX.COM  $15.49" over "$2,340.11"): there a
    /// line of a figure alone is a balance, never the price of a row whose own amount went unread.
    static func printsBalancesUnderRows(_ lines: [VisualLine]) -> Bool {
        zip(lines, lines.dropFirst()).contains { row, under in
            isFigureOnly(under.text) && !isFigureOnly(row.text) && !ReceiptTextAnalyzer.moneyFigures(in: row.text).isEmpty
        }
    }

    static func isFigureOnly(_ text: String) -> Bool {
        let figures = statementMoneyFigures(in: text)
        guard !figures.isEmpty else { return false }
        var rest = text as NSString
        for figure in figures.reversed() { rest = rest.replacingCharacters(in: figure.range, with: " ") as NSString }
        return !(rest as String).contains(where: \.isLetter)
    }

    /// A figure with a balance's label right under it ("2.341,55 €" over "Kontostand"): the figure is that balance.
    static func isLabelledABalance(_ line: VisualLine, by next: VisualLine?) -> Bool {
        guard let next, line.minY - next.maxY <= 0.03, ReceiptTextAnalyzer.moneyFigures(in: next.text).isEmpty else { return false }
        return isIncomeOrTransfer(next.text.lowercased())
    }

    // MARK: - How often, from the days between charges

    /// The billing period these days repeat at, and whether they repeat at all. Every gap between them must be one to
    /// three of that period (a month missed on the screen does not break a monthly rhythm: 30 and 61 days are
    /// monthly) and at least one gap must be the period itself. A shop needs three days or more for a period shorter
    /// than a month: two coffees a week apart at the same price are not a subscription. Gaps all of 58 to 63 days
    /// repeat with no period of their own here. Nil when there are fewer than two days or the gaps agree on nothing.
    static func rhythm(of days: [Date], unknownMerchant: Bool = false) -> (frequency: BillingFrequency?, repeats: Bool)? {
        let sorted = days.sorted()
        guard sorted.count >= 2 else { return nil }
        let gaps = zip(sorted, sorted.dropFirst()).map { Int(($1.timeIntervalSince($0) / 86_400).rounded()) }
        let periods: [(range: ClosedRange<Int>, frequency: BillingFrequency)] = [
            (6...8, .weekly), (13...15, .biweekly), (26...33, .monthly),
            (88...94, .quarterly), (179...186, .semiannual), (360...370, .yearly)
        ]
        for period in periods {
            let multiples = gaps.map { gap in (1...3).first { (period.range.lowerBound * $0...period.range.upperBound * $0).contains(gap) } }
            guard multiples.allSatisfy({ $0 != nil }), multiples.contains(1) else { continue }
            if unknownMerchant, period.frequency == .weekly || period.frequency == .biweekly, sorted.count < 3 { return nil }
            return (period.frequency, true)
        }
        return gaps.allSatisfy { (58...63).contains($0) } ? (nil, true) : nil
    }

    /// The days a charge was seen on, each once: the same row in two overlapping screenshots is one charge.
    static func days(_ first: [Date], _ second: [Date]) -> [Date] {
        var out = first
        for day in second where !out.contains(where: { abs($0.timeIntervalSince(day)) < 43_200 }) { out.append(day) }
        return out.sorted()
    }
}
