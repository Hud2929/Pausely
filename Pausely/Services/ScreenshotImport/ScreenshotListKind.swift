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
        let hasSubHeader = lowered.contains {
            ["subscriptions", "abos", "abonnements", "suscripciones", "サブスクリプション", "الاشتراكات"].contains($0)
        }
        let hasActiveOrInactive = lowered.contains { isActiveHeader($0) || isInactiveHeader($0) }
        let isApple = !hasNonApple && (hasExplicitApple || (hasSubHeader && hasActiveOrInactive) || hasSubHeader)
        let listRepeats = isApple || hasGooglePlay || hasActiveOrInactive
            || lowered.contains { recurringListHeaders.contains($0) }
        let method: String? = hasGooglePlay ? "Google Play" : (isApple ? "Apple" : nil)
        return (isApple, listRepeats, method)
    }

    /// The words of a list of bills, recurring charges or subscriptions in a heading or a tab, in the app's languages.
    private static let billsWords = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:bills?|bill\s+pay|payees?|need\s+to\s+pay|recurring|subscriptions?|standing\s+orders?|direct\s+debits?|"#
        + #"rechnungen|daueraufträge|lastschriften|abos?|abonnements?|factures?|prélèvements|échéances|facturas?|recibos|suscripciones|"#
        + #"domiciliaciones|pagos\s+recurrentes|請求|定期|サブスク|引き落とし|فواتير|اشتراكات|الاشتراكات|المدفوعات\s+المتكررة)(?!\p{L})"#,
        options: [.caseInsensitive])

    /// A page that lists bills or recurring charges (a "Bill Pay", "Recurring" or "Lower your bills" page): a heading says so,
    /// and the rows under it carry days (two or more: "Due 01/10/26", "in 6 days", "August 3"). There every row repeats, with
    /// or without its price (a bill stays a bill, shown unticked).
    static func isBillsList(_ lines: [VisualLine], now: Date, calendar: Calendar) -> Bool {
        // The heading: a run of five words or fewer with no figure, the rest of its line only controls ("+", "‹"), never a
        // button among others ("Geld senden  Kontodetails  Daueraufträge"), a label beside a figure ("Bills  £120.00"), the
        // kind of payment under a row ("Card subscription", "Direct Debit · Ref NETFLIX.COM") or any line tight under a row.
        let heading = lines.indices.first { index in
            let line = lines[index]
            let says = line.parts.contains { run in
                let words = run.text.split(whereSeparator: \.isWhitespace)
                guard words.count <= 5, !run.text.contains(where: \.isNumber), !isRowLabel(run.text.lowercased()),
                      billsWords?.firstMatch(in: run.text, range: NSRange(location: 0, length: (run.text as NSString).length)) != nil
                else { return false }
                return line.parts.allSatisfy { $0 == run || $0.text.filter(\.isLetter).count <= 1 && !$0.text.contains(where: \.isNumber) }
            }
            guard says, index > 0 else { return says }
            return statementMoneyFigures(in: lines[index - 1].text).isEmpty || lines[index - 1].minY - line.maxY > 0.085
        }
        guard let heading else { return false }
        let days = lines[(heading + 1)...].filter { line in
            let text = line.parts.filter { statementMoneyFigures(in: $0.text).isEmpty }.map(\.text).joined(separator: " ")
            guard !text.isEmpty else { return false }
            if dayOnlyLine(text, now: now, calendar: calendar) != nil || daysFromNow(text, now: now, calendar: calendar) != nil { return true }
            let dated = extractDateInfo(in: text.lowercased(), now: now, calendar: calendar)
            return dated.hasKeyword && dated.date != nil
        }
        return days.count >= 2
    }

    /// A link or a button beside a row ("Lower for me ›", "See all >"): words that end in a chevron, never a name.
    static func isLinkText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last, "›>»→".contains(last), statementMoneyFigures(in: trimmed).isEmpty else { return false }
        return trimmed.split(whereSeparator: \.isWhitespace).count <= 5
    }

    /// A share of a whole under a row ("11%", "33.33%"): the row is a category's or a holding's total, never a charge.
    static func isShareLine(_ text: String) -> Bool {
        text.range(of: #"^\s*[+\-−]?\d{1,3}(?:[.,]\d{1,2})?\s?%\s*$"#, options: .regularExpression) != nil
    }
}
