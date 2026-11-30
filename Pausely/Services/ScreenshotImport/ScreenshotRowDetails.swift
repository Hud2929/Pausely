import CoreGraphics
import Foundation

/// R20 (2026-11-30): what a row says about itself, never its name, and what keeps a row off the review. A line that
/// states a day, a state or an action about the row ("Last paid on 01 Mar 2025", "Due on 01 Jul", "Scheduled payment",
/// "Renews 3 Dec") is that row's detail; a title or navigation bar is no row's name; a state that says the payment never
/// happened keeps the row out; a one-time payment is never counted as repeating; a date with a label of its own ("Next
/// installment: 20/06/2023", "valid until", "as of") is the account's, not a charge's day; a budget's progress under a
/// row ("$309 left of $400") makes that row a budget's line.
extension ScreenshotParser {

    /// A row's detail, in the app's languages: a day or a state said about the row, at the start of the line.
    private static let rowDetail = try? NSRegularExpression(pattern:
        #"^\s*(?:last\s+paid|paid(?:\s+on)?|next\s+(?:payment|charge|bill|due)|due(?:\s+(?:on|in|by))?|scheduled(?:\s+payment)?|"#
        + #"renews?(?:\s+on)?|renewal|billed(?:\s+on)?|charged(?:\s+on)?|payment\s+date|expires?(?:\s+on)?|starts?\s+on|"#
        + #"zuletzt\s+(?:bezahlt|gezahlt)|bezahlt\s+am|nächste\s+(?:zahlung|abbuchung|buchung)|fällig(?:\s+am)?|geplant(?:e\s+zahlung)?|"#
        + #"verlängert\s+sich|dernier\s+paiement|payé\s+le|prochain\s+(?:paiement|prélèvement)|échéance|prévu\s+le|renouvel|"#
        + #"último\s+pago|pagado\s+el|próximo\s+(?:pago|cargo|cobro)|vence(?:\s+el)?|programado|se\s+renueva|前回|次回|支払日|引落日|"#
        + #"更新日|آخر\s+دفعة|الدفعة\s+التالية|تاريخ\s+الاستحقاق|مستحق|يتجدد)(?!\p{L})"#, options: [.caseInsensitive])

    /// A state alone, said about a row ("Scheduled payment", "Paid", "Pending"): its detail too.
    private static let rowState: Set<String> = [
        "scheduled payment", "scheduled", "paid", "sent", "received", "pending", "processing", "completed", "posted",
        "geplant", "bezahlt", "gesendet", "ausstehend", "vorgemerkt", "programmé", "payé", "envoyé", "en attente",
        "programado", "pagado", "enviado", "pendiente", "予定", "支払済み", "保留中", "مجدول", "مدفوع", "قيد الانتظار",
    ]

    /// Whether a line is what a row says about itself, never its name (R20 a).
    static func isRowDetail(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":.")))
        if rowState.contains(lower) { return true }
        return rowDetail?.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length)) != nil
    }

    /// The detail a name was read with, taken off its end ("Northfield Energy Scheduled payment" is Northfield Energy's).
    static func withoutTrailingState(_ name: String) -> String {
        let lower = name.lowercased()
        for state in rowState.sorted(by: { $0.count > $1.count }) where lower.hasSuffix(" " + state) {
            return String(name.dropLast(state.count)).trimmingCharacters(in: .whitespaces)
        }
        return name
    }

    /// A state that says the payment never happened or was undone (R20): the row stays out.
    private static let failedState = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:expired|failed|declined|unsuccessful|cancell?ed|rejected|reversed|refunded|abgelehnt|fehlgeschlagen|"#
        + #"abgelaufen|storniert|zurückgebucht|échoué|refusé|expiré|annulé|rejeté|fallid[oa]|rechazad[oa]|cancelad[oa]|caducad[oa]|"#
        + #"devuelt[oa]|失敗|期限切れ|キャンセル|拒否|فشل|مرفوض|منتهي|ملغى|ملغاة)(?!\p{L})"#, options: [.caseInsensitive])

    /// Not a subscription's end day ("Expired Oct 10, 2026", "Cancelled on 3 Dec"): that row ended, and is shown as ended.
    static func saysItNeverHappened(_ text: String) -> Bool {
        guard failedState?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil else { return false }
        return text.range(of: #"(?i)^\s*(?:expired|expires|ended|cancell?ed|abgelaufen|gekündigt|expiré|résilié|caducad[oa]|vencid[oa]|cancelad[oa])\s+.*\d"#,
                          options: .regularExpression) == nil
    }

    /// A one-time payment, as a section's heading or a row's label: never a repeating charge (R20).
    private static let oneTime = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:one[-\s]?time|one[-\s]?off|single\s+payment|einmalig|einmalige|ponctuel(?:le)?s?|paiement\s+unique|"#
        + #"pago\s+único|pagos\s+únicos|único|一回限り|1回のみ|لمرة\s+واحدة)(?!\p{L})"#, options: [.caseInsensitive])

    static func isOneTime(_ text: String) -> Bool {
        oneTime?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// A date with a label of its own: the account's (as of, statement date, valid until, updated, opened, next
    /// installment), never a charge's day. Only a list of bills reads "due" as a row's day (R20 c).
    private static let accountDate = try? NSRegularExpression(pattern:
        #"(?<!\p{L})(?:as\s+of|statement(?:\s+date)?|valid\s+(?:until|thru|through)|exp(?:ires|iry)?|updated|opened|member\s+since|"#
        + #"since|(?:next\s+)?installment|payment\s+due|due\s+date|minimum\s+payment|stand(?:\s+vom)?|gültig\s+bis|aktualisiert|"#
        + #"eröffnet|seit|nächste\s+rate|valable\s+jusqu|mis\s+à\s+jour|ouvert\s+le|depuis|prochaine\s+échéance|válid[oa]\s+hasta|"#
        + #"actualizad[oa]|abiert[oa]|desde|próxima\s+cuota|cuota|時点|有効期限|次回返済|اعتبارا\s+من|صالح\s+حتى|تم\s+التحديث|القسط)(?!\p{L})"#,
        options: [.caseInsensitive])

    static func isAccountDate(_ text: String) -> Bool {
        accountDate?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// A navigation or title bar: a back mark first ("<", "‹"), then a title and perhaps an action ("Add", "Edit"). Never a
    /// row, never a name (R20 a).
    static func isNavigationBar(_ line: VisualLine) -> Bool {
        let runs = line.parts.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        guard (2...4).contains(runs.count), let first = runs.first?.text.trimmingCharacters(in: .whitespaces),
              ["<", "‹", "〈", "←", "＜", "‹ Back", "< Back"].contains(first) else { return false }
        return runs.dropFirst().allSatisfy { statementMoneyFigures(in: $0.text).isEmpty && $0.text.split(separator: " ").count <= 4 }
    }

    /// A card's own number and its expiry ("4772 1330 6949 2806  12/16"), or a masked account beside a balance
    /// ("Checking ...3829"): the account's line, never a charge's (R20 c).
    private static let cardNumber = try? NSRegularExpression(pattern:
        #"\b\d{4}(?:\s\d{4}){3}\b|(?:\.{2,}|…|\*{2,}|•{2,})\s?\d{3,4}\b"#)

    /// A card's full number, sixteen digits in fours: its line is the card's, whatever else is on it (an expiry, "12/16").
    static func isCardNumber(_ text: String) -> Bool {
        text.range(of: #"\b\d{4}(?:\s\d{4}){3}\b"#, options: .regularExpression) != nil
    }

    static func isAccountLine(_ text: String) -> Bool {
        cardNumber?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// A budget's progress, its figures read out ("left of", "of", "remaining"): under a row it makes that row a budget's
    /// line, never a charge (R20).
    private static let budgetWords: Set<String> = [
        "left", "of", "remaining", "over", "under", "spent", "budget", "übrig", "von", "verbleibend", "restant", "sur", "reste",
        "quedan", "de", "restante", "残り", "متبقي", "من",
    ]

    static func isBudgetProgress(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        return !words.isEmpty && words.count <= 4 && words.allSatisfy(budgetWords.contains) && words.contains { $0 != "of" && $0 != "de" }
    }

    /// The words of a budget's progress line, with its figures taken out: what stays on the page where the sentence was.
    static func budgetProgressWords(_ text: String) -> String? {
        let words = text.replacingOccurrences(of: #"[^\p{L}\s]+\S*"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return isBudgetProgress(words) ? words : nil
    }
}
