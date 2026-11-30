import CoreGraphics
import Foundation

/// What kind of list a page is (`ScreenshotParser`): Apple's or Google Play's subscriptions, a list under a recurring
/// heading, or (R17) a list of bills or recurring charges, where every row repeats, with or without its price.
extension ScreenshotParser {

    /// Whether the page is Apple's list of subscriptions, whether its every row repeats (Apple's, Google Play's, a list under
    /// a recurring heading), and the payment method its rows carry.
    static func detectPageContext(lines: [VisualLine]) -> (isApple: Bool, listRepeats: Bool, paymentMethod: String?) {
        let lowered = lines.map { $0.text.lowercased().trimmingCharacters(in: .whitespaces) }
        let hasNonApple = lowered.contains { text in
            nonAppleSourceMarkers.contains { text.contains($0) }
        }
        let hasGooglePlay = lowered.contains { $0.contains("google play") || $0.contains("play store") }
        let hasExplicitApple = lowered.contains { appleExplicitMarkers.contains($0) }
        // R20: never the end of a headline carried over from the line above ("Track bills & / subscriptions").
        let hasSubHeader = lowered.indices.contains { index in
            ["subscriptions", "abos", "abonnements", "suscripciones", "サブスクリプション", "الاشتراكات"].contains(lowered[index])
                && !(index > 0 && ["&", "and", "und", "et", "y", "e", "و", ","].contains { lowered[index - 1].hasSuffix($0) })
        }
        let hasActiveOrInactive = lowered.contains { isActiveHeader($0) || isInactiveHeader($0) }
        let isApple = !hasNonApple && (hasExplicitApple || (hasSubHeader && hasActiveOrInactive) || hasSubHeader)
        let listRepeats = isApple || hasGooglePlay || hasActiveOrInactive
            || lowered.contains { recurringListHeaders.contains($0) }
        let method: String? = hasGooglePlay ? "Google Play" : (isApple ? "Apple" : nil)
        return (isApple, listRepeats, method)
    }

    /// The words of a list of bills or payees in a heading, in the app's languages: such a list needs days on its rows too.
    private static let billsWords = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:bills?|bill\s+pay|payees?|need\s+to\s+pay|rechnungen|factures?|échéances|facturas?|recibos|請求|引き落とし|فواتير)(?!\p{L})"#,
        options: [.caseInsensitive])

    /// R19 (e): the words that head a list of recurring payments in real apps: recurring charges and subscriptions, contracts
    /// and fixed costs, direct debits and standing orders. Such a heading makes the list one on its own: its rows repeat
    /// without a day of their own.
    private static let recurringWords = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:recurring|subscriptions?|contracts?|fixed\s+(?:costs?|expenses)|standing\s+orders?|direct\s+debits?|"#
        + #"verträge|vertrag|fixkosten|daueraufträge|lastschriften|abos?|abonnements?|contrats?|charges\s+fixes|frais\s+fixes|"#
        + #"prélèvements|contratos?|gastos\s+fijos|domiciliaciones|suscripciones|pagos\s+recurrentes|固定費|契約|定期|サブスク|"#
        + #"口座振替|العقود|اشتراكات|الاشتراكات|المدفوعات\s+المتكررة|التكاليف\s+الثابتة)(?!\p{L})"#,
        options: [.caseInsensitive])

    /// A page that lists bills or recurring charges (a "Bill Pay", "Recurring" or "Lower your bills" page): a heading says so,
    /// and the rows under it carry days (two or more: "Due 01/10/26", "in 6 days", "August 3"). There every row repeats, with
    /// or without its price (a bill stays a bill, shown unticked).
    static func isBillsList(_ lines: [VisualLine], now: Date, calendar: Calendar) -> Bool {
        if headingIndex(of: recurringWords, in: lines) != nil { return true }
        guard let heading = headingIndex(of: billsWords, in: lines) else { return false }
        let days = lines[(heading + 1)...].filter { line in
            let text = line.parts.filter { statementMoneyFigures(in: $0.text).isEmpty }.map(\.text).joined(separator: " ")
            guard !text.isEmpty else { return false }
            if dayOnlyLine(text, now: now, calendar: calendar) != nil || daysFromNow(text, now: now, calendar: calendar) != nil { return true }
            let dated = extractDateInfo(in: text.lowercased(), now: now, calendar: calendar)
            return dated.hasKeyword && dated.date != nil
        }
        return days.count >= 2
    }

    /// R20: a heading that names a list of recurring payments ("Standing orders", "Direct Debits", "Subscriptions"): it ends
    /// a section of one-time payments.
    static func namesRecurringList(_ text: String) -> Bool {
        guard !text.contains(where: \.isNumber), text.split(separator: " ").count <= 4 else { return false }
        return recurringWords?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func headingIndex(of pattern: NSRegularExpression?, in lines: [VisualLine]) -> Int? {
        // The heading: a run of five words or fewer with no figure, the rest of its line only controls ("+", "‹"), never a
        // button among others ("Geld senden  Kontodetails  Daueraufträge"), a label beside a figure ("Bills  £120.00"), the
        // kind of payment under a row ("Card subscription", "Direct Debit · Ref NETFLIX.COM") or any line tight under a row.
        lines.indices.first { index in
            let line = lines[index]
            let says = line.parts.contains { run in
                guard !run.text.contains(where: \.isNumber) else { return false }
                let words = run.text.split(whereSeparator: \.isWhitespace)
                // A row's kind with its reference ("Direct Debit · Ref NETFLIX.COM") is no heading; "Direct Debits" alone is.
                guard words.count <= 5, !(isRowLabel(run.text.lowercased()) && run.text.contains { "·•|".contains($0) || $0.isNumber }),
                      pattern?.firstMatch(in: run.text, range: NSRange(location: 0, length: (run.text as NSString).length)) != nil
                else { return false }
                // Or the title of a navigation bar ("<  Subscriptions  Add"): it names the page as well (R20).
                return line.parts.allSatisfy { $0 == run || $0.text.filter(\.isLetter).count <= 1 && !$0.text.contains(where: \.isNumber) }
                    || isNavigationBar(line)
            }
            guard says, index > 0 else { return says }
            // Never a line tight under a priced row: that is the row's own kind ("Card subscription"). A section's heading
            // sits apart from the row above it.
            let above = lines[index - 1]
            return statementMoneyFigures(in: above.text).isEmpty || above.minY - line.maxY > max(above.height, line.height) * 0.6
        }
    }

    /// R19 (a): a line that names a period, not a day: a span ("1 Jun - Today", "Nov 1 – Nov 30"), or a chart's axis or a
    /// strip of days (two runs or more, each a day: "1 Mar  16 Mar  31 Mar"). Rows under it take no date from it.
    static func isPeriodLine(_ line: VisualLine, now: Date, calendar: Calendar) -> Bool {
        let text = line.text
        guard text.contains(where: \.isNumber), statementMoneyFigures(in: text).isEmpty else { return false }
        if isDateRange(text) || spanToNow?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
            return true
        }
        return line.parts.filter { dayOnlyLine($0.text, now: now, calendar: calendar) != nil }.count >= 2
    }

    private static let spanToNow = try? NSRegularExpression(pattern:
        #"\d\s*\.?\s*\p{L}*\.?\s*[-–—~]\s*(?:today|now|heute|aujourd'hui|hoy|hoje|今日|現在|اليوم)\s*$"#, options: [.caseInsensitive])

    /// A tab bar at the foot of the page (R18): a row of three tabs or more (`isButtonRow`) in the page's bottom eighth (a
    /// list's own tabs, "Fecha  Emisor  Producto", sit higher),
    /// spread across a third of its width or more (a phone drawn small in a picture). The highest one, when it shows two.
    static func footTabBar(_ lines: [VisualLine]) -> VisualLine? {
        lines.first { line in
            guard line.midY < 0.12, isButtonRow(line), let first = line.parts.map(\.boundingBox.minX).min(),
                  let last = line.parts.map(\.boundingBox.maxX).max() else { return false }
            return last - first >= 0.3
        }
    }

    /// A link or a button beside a row ("Lower for me ›", "See all >"): words that end in a chevron, never a name.
    static func isLinkText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last, "›>»→".contains(last), statementMoneyFigures(in: trimmed).isEmpty else { return false }
        return trimmed.split(whereSeparator: \.isWhitespace).count <= 5
    }

    /// A share of a whole under a row ("11%", "33.33%"): the row is a category's or a holding's total, never a charge.
    static func isShareLine(_ text: String) -> Bool {
        text.contains("%") && text.range(of: #"^\s*[+\-−]?\d{1,3}(?:[.,]\d{1,2})?\s?%\s*$"#, options: .regularExpression) != nil
    }
}
