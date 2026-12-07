import Foundation

/// Date extraction for on-device screenshot parsing across English, German, French, Spanish,
/// Japanese, and Arabic formats. Handles missing-year rollover (forward for upcoming renewals,
/// backward for past bank charges/expirations) and rejects relative durations from `NSDataDetector`.
extension ScreenshotParser {

    struct DateMatch {
        let date: Date?
        let hasKeyword: Bool
    }

    /// How a page writes a date of two small numbers, "02/11/2026": month first or day first.
    enum SlashOrder: Sendable { case monthFirst, dayFirst }

    /// What a bank's page says about itself, read once before its rows: the order of its slash dates (`slashOrder(of:)`),
    /// whether Vision misread the mark in front of its amounts (`marksMisread(_:)`), and whether its rows carry a UK
    /// statement's payment codes (`carriesPaymentCodes(_:)`). Outside a page, nothing: the reader's locale decides.
    struct PageReading: Sendable {
        var slashOrder: SlashOrder?
        var marksMisread = false
        var paymentCodes = false
        /// Most of the page's amounts carry a money-out mark, so one with none is money in (`unmarkedIsMoneyIn(_:)`).
        var unmarkedIsMoneyIn = false
        /// A bank's page, not Apple's: its days are charges already made, so a day without a year is never after today.
        var bank = false
        /// Most amounts carry no mark and some a minus: the minus is money back (`minusIsMoneyIn(_:)`).
        var minusIsMoneyIn = false
        /// The usual height of the rows' amounts (`pageRows(_:now:calendar:)`).
        var amountHeight: CGFloat?
        /// G9: the middle of the line a bank's list starts at (its heading, a state's heading or a day). Nothing above it is
        /// a row or gives a date; nil when the page shows none of these (a crop of rows).
        var listTop: CGFloat?
        /// The towns the page's rows print before their region (`pageTowns(_:)`).
        var towns: Set<String> = []
        /// R15: the page marks money in with "+" and leaves money out unmarked, with no "-" anywhere: an unmarked bare amount
        /// ending a row is a charge (`markedBareAmount`).
        var plusMarksMoneyIn = false
        /// R17: the page lists bills or recurring charges (`isBillsList`): its rows repeat, with or without a price.
        var billsList = false
        /// R15 E4: how many of the page's runs are written in each script (`looksLikeAName`).
        var scripts: [Script: Int] = [:]
    }

    @TaskLocal static var page = PageReading()

    private static let pageSlashDate = try? NSRegularExpression(pattern: #"(?<![\d/])(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?![\d/])"#)

    /// The order a bank's page writes its dates in, from its own dates: a first number over 12 is a day, a second number
    /// over 12 is a day, with or without a year ("14/11" says the page is day first). When every date could be either, the
    /// order that puts none of its dated charges after today: a page of charges lists what was paid. ("12/11/2026" month
    /// first is 11 December, still to come, so "02/11/2026" is 2 November.) Dates with a word of when ("Renews", "Due") are
    /// left out: those are rightly still to come. Nil when the page doesn't say.
    static func slashOrder(of texts: [String], now: Date, calendar: Calendar) -> SlashOrder? {
        var dayFirst = false, monthFirst = false, laterIfMonthFirst = false, laterIfDayFirst = false
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        for text in texts {
            let normalized = ReceiptTextAnalyzer.normalizingDigits(text)
            let lower = normalized.lowercased()
            guard !dateKeywords.contains(where: lower.contains) else { continue }
            let ns = normalized as NSString
            for match in pageSlashDate?.matches(in: normalized, range: NSRange(location: 0, length: ns.length)) ?? [] {
                guard let a = Int(ns.substring(with: match.range(at: 1))), let b = Int(ns.substring(with: match.range(at: 2))),
                      (1...31).contains(a), (1...31).contains(b), !(a == 24 && b == 7), !(a == 7 && b == 24) else { continue }
                let year = match.range(at: 3).location == NSNotFound ? nil : normalizeYear(ns.substring(with: match.range(at: 3)))
                if let year, !(2020...2035).contains(year) { continue }
                if a > 12, b <= 12 { dayFirst = true; continue }
                if b > 12, a <= 12 { monthFirst = true; continue }
                guard let year, a != b, a <= 12, b <= 12 else { continue }
                func day(_ month: Int, _ day: Int) -> Date? { calendar.date(from: DateComponents(year: year, month: month, day: day)) }
                if let date = day(a, b), date >= tomorrow { laterIfMonthFirst = true }
                if let date = day(b, a), date >= tomorrow { laterIfDayFirst = true }
            }
        }
        if dayFirst != monthFirst { return dayFirst ? .dayFirst : .monthFirst }
        guard !dayFirst, laterIfMonthFirst != laterIfDayFirst else { return nil }
        return laterIfMonthFirst ? .dayFirst : .monthFirst
    }

    /// The mark between a day and what it was; a "+" is a bullet Vision misread ("11.09.26 + Ausgang").
    private static let detailSeparators = try? NSRegularExpression(pattern: #"\s*[.·•|,\-–—+]\s+(?=\p{L})"#)

    /// A day and what it was, under a row: "Nov 19 · Automatic Payment", "Nov 19. Payment", "16 Nov - Money Received". The
    /// row's date; the words after it are a status, never a new row.
    static func datedDetail(_ text: String, now: Date, calendar: Calendar, ahead: Bool = false) -> Date? {
        let ns = text as NSString
        for match in detailSeparators?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            if let day = dayOnlyLine(ns.substring(to: match.range.location), now: now, calendar: calendar, ahead: ahead) { return day }
        }
        // R19: what it was, then the day ("Spent · September 22", "Paid • 3 Nov"): a word or two before a bullet or a bar.
        guard text.contains(where: { "·•|".contains($0) }) else { return nil }
        for match in stateSeparators?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            let before = ns.substring(to: match.range.location)
            guard before.split(whereSeparator: \.isWhitespace).count <= 2, before.contains(where: \.isLetter),
                  !before.contains(where: \.isNumber) else { continue }
            if let day = dayOnlyLine(ns.substring(from: match.range.location + match.range.length), now: now, calendar: calendar, ahead: ahead) {
                return day
            }
        }
        return nil
    }

    private static let stateSeparators = try? NSRegularExpression(pattern: #"\s*[·•|]\s*"#)

    private static let futureDateKeywords = [
        "renews", "renew", "next bill", "next charge", "next payment", "next ", "billing date", "due ",
        "trial ends", "free trial", "se renouvelle", "renouvellement", "verlängert", "se renueva",
        "更新日", "更新", "次回請求", "يتجدد", "갱신", "다음 결제", "결제 예정"
    ]

    private static let pastDateKeywords = [
        "expired", "ended ", "cancelled", "canceled", "last charged", "charged on", "paid on",
        "abgelaufen", "expiré", "venció", "期限切れ", "منتهي", "انتهى", "만료됨", "해지됨"
    ]

    private static let dateKeywords: [String] = futureDateKeywords + pastDateKeywords + [
        "expires", "ends ", "cancels ", "läuft ab", "vence", "期限", "ينتهي", "만료", "종료"
    ]

    static func extractDateInfo(in text: String, now: Date, calendar: Calendar) -> DateMatch {
        let normalized = ReceiptTextAnalyzer.normalizingDigits(text)
        let lower = normalized.lowercased()
        let hasFuture = futureDateKeywords.contains { lower.contains($0) }
        let hasPast = pastDateKeywords.contains { lower.contains($0) }
        let hasKeyword = dateKeywords.contains { lower.contains($0) }
        let preferPast = hasPast || !hasFuture

        // 1. Explicit ISO date (2026-12-14), rejecting explicit out-of-range years without falling through.
        switch parseISODate(in: normalized, now: now, calendar: calendar) {
        case .matched(let iso):
            return DateMatch(date: calendar.noon(of: iso), hasKeyword: hasKeyword)
        case .rejected:
            return DateMatch(date: nil, hasKeyword: hasKeyword)
        case .none:
            break
        }

        // 2. Explicit Japanese or Korean date (2026年12月14日, 12月14日, 2026년 12월 14일, 12월 14일, 2026. 12. 14.)
        if let jp = parseJapaneseDate(in: normalized, now: now, calendar: calendar, preferPast: preferPast) {
            return DateMatch(date: calendar.noon(of: jp), hasKeyword: hasKeyword)
        }
        if let ko = parseKoreanDate(in: normalized, now: now, calendar: calendar, preferPast: preferPast) {
            return DateMatch(date: calendar.noon(of: ko), hasKeyword: hasKeyword)
        }

        // 3. Explicit month-day pattern across EN/DE/FR/ES/AR ("Dec 14", "14. Dez. 2026", "14 de dic. de 2026", "14 ديسمبر 2026")
        if let explicit = parseMonthDay(in: normalized, now: now, calendar: calendar, preferPast: preferPast) {
            return DateMatch(date: calendar.noon(of: explicit), hasKeyword: hasKeyword)
        }

        // 4. Explicit numeric dates (MM/DD/YYYY, DD.MM.YYYY, MM/DD), rejecting explicit out-of-range years without falling through.
        switch parseNumericDate(in: normalized, now: now, calendar: calendar, preferPast: preferPast, hasKeyword: hasKeyword) {
        case .matched(let numeric):
            return DateMatch(date: calendar.noon(of: numeric), hasKeyword: hasKeyword)
        case .rejected:
            return DateMatch(date: nil, hasKeyword: hasKeyword)
        case .none:
            break
        }

        // 5. Fallback to per-thread cached NSDataDetector, rejecting durations ("7 days", "1 month"), ratios ("24/7"), and bare weekdays ("Monday.com").
        if let detector = cachedDateDetector() {
            let ns = normalized as NSString
            let range = NSRange(location: 0, length: ns.length)
            for match in detector.matches(in: normalized, options: [], range: range) {
                guard let detected = match.date else { continue }
                let fragment = ns.substring(with: match.range)
                guard isConcreteDateFragment(fragment) else { continue }
                let year = calendar.component(.year, from: detected)
                guard (2020...2035).contains(year) else { continue }
                let days = abs(calendar.calendarDays(from: now, to: detected))
                if days <= 1_100 {
                    return DateMatch(date: calendar.noon(of: detected), hasKeyword: hasKeyword)
                }
            }
        }
        return DateMatch(date: nil, hasKeyword: hasKeyword)
    }

    /// Strips a leading transaction date from a 3-column bank row ("Nov 19  NETFLIX.COM", "11/19  SPOTIFY",
    /// "2026-11-19  Equinox") and returns the remaining text plus the parsed date.
    static func stripLeadingDate(from text: String, now: Date, calendar: Calendar) -> (remainder: String, date: Date?) {
        let normalized = ReceiptTextAnalyzer.normalizingDigits(text)
        let ns = normalized as NSString
        let full = NSRange(location: 0, length: ns.length)
        for regex in leadingDateRegexes {
            guard let regex, let match = regex.firstMatch(in: normalized, range: full) else { continue }
            let prefix = ns.substring(with: match.range)
            let parsed = extractDateInfo(in: prefix, now: now, calendar: calendar).date
            guard parsed != nil else { continue }
            let tail = ns.substring(from: match.range.location + match.range.length)
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—−·•|:")))
            if !tail.isEmpty {
                return (tail, parsed)
            }
        }
        return (text, nil)
    }

    /// The day a line names when that is all it says: a date over a group of a bank's rows ("Nov 19, 2026",
    /// "19.11.2026", "Thu, 19 Nov", "Today", "Gestern", "19 Nov, 08:12"). Nil when the line says anything else,
    /// a period or a keyword ("Monthly · next 19 Dec") included, or names a month without a day ("November 2026").
    /// `ahead` is a list of renewals still to come ("Upcoming"): a weekday there is the next such day, today included.
    static func dayOnlyLine(_ text: String, now: Date, calendar: Calendar, ahead: Bool = false) -> Date? {
        if let weekday = weekdays[text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()] {
            let forward = (weekday - calendar.component(.weekday, from: now) + 7) % 7
            let days = ahead ? forward : forward == 0 ? -7 : forward - 7
            return calendar.noon(of: calendar.date(byAdding: .day, value: days, to: now) ?? now)
        }
        var lower = ReceiptTextAnalyzer.normalizingDigits(text).lowercased()
            .replacingOccurrences(of: #"(?<![\d:])\d{1,2}:\d{2}(?::\d{2})?(?:\s?[ap]\.?m\.?)?(?![\d:])"#, with: " ", options: .regularExpression)
        var offset: Int?
        for (word, back) in relativeDays where lower.contains(word) {
            let bounded = word.unicodeScalars.allSatisfy { $0.value < 0x0590 }
                ? lower.range(of: #"(?<!\p{L})\#(NSRegularExpression.escapedPattern(for: word))(?!\p{L})"#, options: .regularExpression) != nil
                : true
            guard bounded else { continue }
            offset = back
            lower = lower.replacingOccurrences(of: word, with: " ")
        }
        guard offset != nil || lower.contains(where: \.isNumber) else { return nil }
        // Korean weekdays go whole first ("월요일" holds the month's "월" and the day's "일").
        let words = lower.replacingOccurrences(of: "[일월화수목금토]요일|[年月日曜火水木金土년월일()（）]", with: " ", options: .regularExpression)
            .split { !$0.isLetter }.map(String.init)
        guard words.allSatisfy({ monthMap[$0] != nil || dayWords.contains($0) }) else { return nil }
        let info = extractDateInfo(in: lower, now: now, calendar: calendar)
        guard !info.hasKeyword, extractFrequency(in: lower) == nil else { return nil }
        if let date = info.date, lower.range(of: #"(?<!\d)\d{1,2}(?!\d)"#, options: .regularExpression) != nil || lower.contains("日") {
            return date
        }
        guard words.isEmpty, let offset, lower.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)).isEmpty else { return nil }
        return calendar.noon(of: calendar.date(byAdding: .day, value: -offset, to: now) ?? now)
    }

    static func isMonthName(_ word: String) -> Bool {
        monthMap[word.lowercased().trimmingCharacters(in: .punctuationCharacters)] != nil
    }

    /// A weekday alone, as an app heads this week's rows ("Saturday", "Samstag"): the last such day before today (the next
    /// one, today included, in a list of renewals to come), in the app's six languages (1 is Sunday, as `Calendar` counts).
    private static let weekdays: [String: Int] = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
        "sonntag": 1, "montag": 2, "dienstag": 3, "mittwoch": 4, "donnerstag": 5, "freitag": 6, "samstag": 7,
        "dimanche": 1, "lundi": 2, "mardi": 3, "mercredi": 4, "jeudi": 5, "vendredi": 6, "samedi": 7,
        "domingo": 1, "lunes": 2, "martes": 3, "miércoles": 4, "jueves": 5, "viernes": 6, "sábado": 7,
        "日曜日": 1, "月曜日": 2, "火曜日": 3, "水曜日": 4, "木曜日": 5, "金曜日": 6, "土曜日": 7,
        "일요일": 1, "월요일": 2, "화요일": 3, "수요일": 4, "목요일": 5, "금요일": 6, "토요일": 7,
        "الأحد": 1, "الاثنين": 2, "الإثنين": 2, "الثلاثاء": 3, "الأربعاء": 4, "الخميس": 5, "الجمعة": 6, "السبت": 7]

    /// A day counted from today ("in 3 days · Monthly", "dans 3 jours", "in 3 Tagen", "en 3 días", "3日後", "3일 후",
    /// "بعد 3 أيام"): a renewal still to come.
    private static let daysAhead = try? NSRegularExpression(pattern:
        #"(?i)(?:\bin|\bdans|\ben|بعد)\s+(\d{1,3})\s+(days?|weeks?|jours?|semaines?|tagen|tag|wochen|woche|d[ií]as?|semanas?|يوم|أيام|أسبوع|أسابيع)(?!\p{L})|(\d{1,3})\s*(日|週間|일|주)\s*(?:後|후)"#)

    static func daysFromNow(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let text = ReceiptTextAnalyzer.normalizingDigits(text), ns = text as NSString
        guard let match = daysAhead?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let first = match.range(at: 1).location != NSNotFound
        guard let count = Int(ns.substring(with: match.range(at: first ? 1 : 3))) else { return nil }
        let unit = ns.substring(with: match.range(at: first ? 2 : 4)).lowercased()
        let weeks = ["week", "semaine", "woche", "semana", "週", "주", "أسبوع", "أسابيع"].contains { unit.hasPrefix($0) }
        return calendar.date(byAdding: .day, value: weeks ? count * 7 : count, to: now).map { calendar.noon(of: $0) }
    }

    /// "Today", "Yesterday" and "Tomorrow" in the app's seven languages, and how many days back each is (tomorrow is one
    /// ahead, as a list of renewals to come heads its rows).
    private static let relativeDays: [(String, Int)] = [
        ("aujourd'hui", 0), ("aujourd’hui", 0), ("today", 0), ("heute", 0), ("hoy", 0), ("今日", 0), ("本日", 0), ("اليوم", 0),
        ("오늘", 0),
        ("yesterday", 1), ("gestern", 1), ("hier", 1), ("ayer", 1), ("昨日", 1), ("الأمس", 1), ("أمس", 1), ("امس", 1),
        ("어제", 1),
        ("tomorrow", -1), ("morgen", -1), ("demain", -1), ("mañana", -1), ("明日", -1), ("غدًا", -1), ("غداً", -1), ("غدا", -1),
        ("내일", -1)
    ]

    /// Words a date line may hold besides the month: weekdays, "de", "le", "at".
    private static let dayWords: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "mon", "tue", "tues", "wed", "thu", "thur", "thurs", "fri", "sat", "sun",
        "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag", "mo", "di", "mi", "do", "fr", "sa", "so",
        "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "lun", "mer", "jeu", "ven", "sam", "dim",
        "lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo", "mié", "jue", "vie", "sáb", "dom",
        "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت", "الأحد",
        "st", "nd", "rd", "th", "er", "de", "le", "of", "the", "at", "um", "à", "a", "las", "am"
    ]

    // MARK: - Internal Parsers

    private static let leadingDateRegexes: [NSRegularExpression?] = [
        try? NSRegularExpression(pattern: #"^\d{4}[-/]\d{1,2}[-/]\d{1,2}(?:\s+|[·•|\-–—]\s*)"#),
        try? NSRegularExpression(pattern: #"^\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?\.?(?:\s+|[·•|\-–—]\s*)"#),
        try? NSRegularExpression(pattern: #"^(?:[A-Za-zÀ-ÿ]{3,10})\.?\s+\d{1,2}(?:st|nd|rd|th)?(?:,?\s+\d{4})?(?:\s+|[·•|\-–—]\s*)"#, options: [.caseInsensitive]),
        try? NSRegularExpression(pattern: #"^\d{1,2}\.?\s+(?:de\s+)?[A-Za-zÀ-ÿ]{3,10}\.?(?:(?:\s+de)?,?\s+\d{4})?(?:\s+|[·•|\-–—]\s*)"#, options: [.caseInsensitive])
    ]

    private enum ExplicitParseResult {
        case matched(Date)
        case rejected
        case none
    }

    private static let isoRegex = try? NSRegularExpression(pattern: #"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#)
    private static let jpRegex = try? NSRegularExpression(pattern: #"(?:(20\d{2})\s*年\s*)?(\d{1,2})\s*月\s*(\d{1,2})\s*日"#)
    /// Korean dates: "2026년 12월 14일", "12월 14일", and the short form the Korean locale writes, "2026. 12. 14.".
    private static let koRegex = try? NSRegularExpression(pattern: #"(?:(20\d{2})\s*년\s*)?(\d{1,2})\s*월\s*(\d{1,2})\s*일"#)
    private static let koDottedRegex = try? NSRegularExpression(pattern: #"(?<![\d.])(20\d{2})\.\s?(\d{1,2})\.\s?(\d{1,2})\.?(?![\d])"#)
    private static let dotDateRegex = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})?(?!\d)"#)
    private static let slashDateRegex = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?![\d/])"#)
    private static let nonDateRatioPattern = try? NSRegularExpression(pattern: #"^\s*(?:24/7|7/24)\s*$"#)
    private static let durationPattern = try? NSRegularExpression(
        pattern: #"(?i)\b(?:\d+\s*[-–]?\s*(?:days?|weeks?|wks?|months?|mos?|years?|yrs?|hours?|hrs?|mins?|minutes?|gb|tb)|today|yesterday|tomorrow|every\s+\d+|for\s+\d+)\b"#
    )
    private static let bareTimePattern = try? NSRegularExpression(pattern: #"^\s*\d{1,2}:\d{2}(?:\s?[AP]M)?\s*$"#, options: [.caseInsensitive])

    private static func isConcreteDateFragment(_ fragment: String) -> Bool {
        let trimmed = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(where: \.isNumber) else { return false }
        let full = NSRange(location: 0, length: (trimmed as NSString).length)
        if bareTimePattern?.firstMatch(in: trimmed, range: full) != nil { return false }
        if nonDateRatioPattern?.firstMatch(in: trimmed, range: full) != nil { return false }
        if durationPattern?.firstMatch(in: trimmed, range: full) != nil { return false }
        return true
    }

    private static func buildDate(month: Int, day: Int, year: Int?, now: Date, calendar: Calendar, preferPast: Bool) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        func exactDate(year y: Int) -> Date? {
            guard let d = calendar.date(from: DateComponents(year: y, month: month, day: day, hour: 12)),
                  calendar.component(.month, from: d) == month,
                  calendar.component(.day, from: d) == day else { return nil }
            return d
        }
        if let year {
            guard (2020...2035).contains(year) else { return nil }
            return exactDate(year: year)
        }
        let currentYear = calendar.component(.year, from: now)
        let candidate = exactDate(year: currentYear)
            ?? (month == 2 && day == 29 ? exactDate(year: preferPast ? currentYear - 1 : currentYear + 1) : nil)
        guard let candidate else { return nil }
        let delta = calendar.calendarDays(from: now, to: candidate)
        if preferPast {
            // A renewal may be days away; a bank's charge never is ("Nov 30" on 23 Nov is last year's).
            if delta > (page.bank ? 0 : 14) {
                return exactDate(year: currentYear - 1) ?? candidate
            }
        } else {
            if delta < -30 {
                return exactDate(year: currentYear + 1) ?? candidate
            }
        }
        return candidate
    }

    private static func parseISODate(in text: String, now: Date, calendar: Calendar) -> ExplicitParseResult {
        let ns = text as NSString
        guard let match = isoRegex?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let y = Int(ns.substring(with: match.range(at: 1))),
              let m = Int(ns.substring(with: match.range(at: 2))),
              let d = Int(ns.substring(with: match.range(at: 3))) else { return .none }
        if let date = buildDate(month: m, day: d, year: y, now: now, calendar: calendar, preferPast: false) {
            return .matched(date)
        }
        return .rejected
    }

    private static func parseJapaneseDate(in text: String, now: Date, calendar: Calendar, preferPast: Bool) -> Date? {
        let ns = text as NSString
        guard let match = jpRegex?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let m = Int(ns.substring(with: match.range(at: 2))),
              let d = Int(ns.substring(with: match.range(at: 3))) else { return nil }
        let y = match.range(at: 1).location != NSNotFound ? Int(ns.substring(with: match.range(at: 1))) : nil
        return buildDate(month: m, day: d, year: y, now: now, calendar: calendar, preferPast: preferPast)
    }

    private static func parseKoreanDate(in text: String, now: Date, calendar: Calendar, preferPast: Bool) -> Date? {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        for regex in [koRegex, koDottedRegex] {
            guard let match = regex?.firstMatch(in: text, range: full),
                  let m = Int(ns.substring(with: match.range(at: 2))),
                  let d = Int(ns.substring(with: match.range(at: 3))), (1...12).contains(m), (1...31).contains(d) else { continue }
            let y = match.range(at: 1).location != NSNotFound ? Int(ns.substring(with: match.range(at: 1))) : nil
            return buildDate(month: m, day: d, year: y, now: now, calendar: calendar, preferPast: preferPast)
        }
        return nil
    }

    /// True when the reader's locale formats slash dates day-first (DD/MM) rather than month-first (MM/DD).
    private static func prefersDayFirstSlashDates() -> Bool {
        let locale = L10n.locale
        let template = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? "M/d/y"
        guard let dPos = template.firstIndex(of: "d"), let mPos = template.firstIndex(of: "M") else { return false }
        return dPos < mPos
    }

    private static func parseNumericDate(in text: String, now: Date, calendar: Calendar, preferPast: Bool, hasKeyword: Bool = false) -> ExplicitParseResult {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var sawOutOfRangeYear = false
        // European dot format: DD.MM.YYYY or DD.MM.
        if let match = dotDateRegex?.firstMatch(in: text, range: full),
           let d = Int(ns.substring(with: match.range(at: 1))),
           let m = Int(ns.substring(with: match.range(at: 2))),
           (1...12).contains(m), (1...31).contains(d) {
            let y: Int? = match.range(at: 3).location != NSNotFound ? normalizeYear(ns.substring(with: match.range(at: 3))) : nil
            if let date = buildDate(month: m, day: d, year: y, now: now, calendar: calendar, preferPast: preferPast) {
                return .matched(date)
            }
            if let y, !(2020...2035).contains(y) { sawOutOfRangeYear = true }
        }
        // Slash format: MM/DD[/YYYY] or DD/MM[/YYYY]
        for match in slashDateRegex?.matches(in: text, range: full) ?? [] {
            guard let a = Int(ns.substring(with: match.range(at: 1))),
                  let b = Int(ns.substring(with: match.range(at: 2))) else { continue }
            let y: Int? = match.range(at: 3).location != NSNotFound ? normalizeYear(ns.substring(with: match.range(at: 3))) : nil
            // Reject common non-date ratios ("24/7 support", "7/24") and prose fractions ("1/2 off", "2/3").
            if y == nil && ((a == 24 && b == 7) || (a == 7 && b == 24)) { continue }
            if y == nil && !hasKeyword && a < b && b <= 4 && ns.length > match.range.length + 2 { continue }
            if let y, !(2020...2035).contains(y) {
                sawOutOfRangeYear = true
                continue
            }
            if (1...12).contains(a), (1...12).contains(b), page.slashOrder.map({ $0 == .dayFirst }) ?? prefersDayFirstSlashDates() {
                if let date = buildDate(month: b, day: a, year: y, now: now, calendar: calendar, preferPast: preferPast) {
                    return .matched(date)
                }
            }
            if (1...12).contains(a), (1...31).contains(b) {
                if let date = buildDate(month: a, day: b, year: y, now: now, calendar: calendar, preferPast: preferPast) {
                    return .matched(date)
                }
            }
            if (13...31).contains(a), (1...12).contains(b) {
                if let date = buildDate(month: b, day: a, year: y, now: now, calendar: calendar, preferPast: preferPast) {
                    return .matched(date)
                }
            }
        }
        return sawOutOfRangeYear ? .rejected : .none
    }

    private static func normalizeYear(_ token: String) -> Int? {
        guard let v = Int(token) else { return nil }
        return v < 100 ? 2000 + v : v
    }

    private static func cachedDateDetector() -> NSDataDetector? {
        let slot = "pausely.screenshot.dateDetector"
        if let cached = Thread.current.threadDictionary[slot] as? NSDataDetector {
            return cached
        }
        guard let created = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        Thread.current.threadDictionary[slot] = created
        return created
    }

    private static let monthMap: [String: Int] = [
        "jan": 1, "january": 1, "januar": 1, "janvier": 1, "janv": 1, "enero": 1, "ene": 1, "يناير": 1,
        "feb": 2, "february": 2, "februar": 2, "février": 2, "févr": 2, "fevr": 2, "fevrier": 2, "febrero": 2, "فبراير": 2,
        "mar": 3, "march": 3, "märz": 3, "mär": 3, "marz": 3, "mars": 3, "marzo": 3, "مارس": 3,
        "apr": 4, "april": 4, "avril": 4, "avr": 4, "abril": 4, "abr": 4, "أبريل": 4, "ابريل": 4,
        "may": 5, "mai": 5, "mayo": 5, "مايو": 5,
        "jun": 6, "june": 6, "juni": 6, "juin": 6, "junio": 6, "يونيو": 6,
        "jul": 7, "july": 7, "juli": 7, "juillet": 7, "juil": 7, "julio": 7, "يوليو": 7,
        "aug": 8, "august": 8, "août": 8, "aoû": 8, "aout": 8, "agosto": 8, "ago": 8, "أغسطس": 8, "اغسطس": 8,
        "sep": 9, "sept": 9, "september": 9, "septembre": 9, "septiembre": 9, "سبتمبر": 9,
        "oct": 10, "october": 10, "oktober": 10, "okt": 10, "octobre": 10, "octubre": 10, "أكتوبر": 10, "اكتوبر": 10,
        "nov": 11, "november": 11, "novembre": 11, "noviembre": 11, "نوفمبر": 11,
        "dec": 12, "december": 12, "dezember": 12, "dez": 12, "décembre": 12, "déc": 12, "diciembre": 12, "dic": 12, "ديسمبر": 12
    ]

    private static let monthFirstRegex = try? NSRegularExpression(
        pattern: #"\b([A-Za-zÀ-ÿ\u0600-\u06FF]{3,12})\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?\b"#,
        options: [.caseInsensitive]
    )

    private static let dayFirstRegex = try? NSRegularExpression(
        pattern: #"\b(\d{1,2})\.?\s+(?:de\s+)?([A-Za-zÀ-ÿ\u0600-\u06FF]{3,12})\.?(?:(?:\s+de)?,?\s+(\d{4}))?\b"#,
        options: [.caseInsensitive]
    )

    private static func parseMonthDay(in text: String, now: Date, calendar: Calendar, preferPast: Bool) -> Date? {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        func resolved(monthToken: String, dayToken: String, yearToken: String?) -> Date? {
            guard let month = monthMap[monthToken.lowercased()], let day = Int(dayToken) else { return nil }
            let year = yearToken.flatMap(Int.init)
            return buildDate(month: month, day: day, year: year, now: now, calendar: calendar, preferPast: preferPast)
        }

        // Enumerate ALL matches so preceding words+numbers ("for 7 days, renews Dec 14") never hide the date.
        for match in monthFirstRegex?.matches(in: text, range: full) ?? [] {
            let monthToken = ns.substring(with: match.range(at: 1))
            let dayToken = ns.substring(with: match.range(at: 2))
            let yearToken = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : nil
            if let date = resolved(monthToken: monthToken, dayToken: dayToken, yearToken: yearToken) { return date }
        }
        for match in dayFirstRegex?.matches(in: text, range: full) ?? [] {
            let dayToken = ns.substring(with: match.range(at: 1))
            let monthToken = ns.substring(with: match.range(at: 2))
            let yearToken = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : nil
            if let date = resolved(monthToken: monthToken, dayToken: dayToken, yearToken: yearToken) { return date }
        }
        return nil
    }
}
