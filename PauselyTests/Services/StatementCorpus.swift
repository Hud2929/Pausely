import CoreGraphics
import UIKit
@testable import Pausely

/// One run of text as a bank's screen draws it: points from the left edge (from the right edge when
/// `right`), the top of the text, and its size.
struct StatementInk {
    let text: String
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
    let right: Bool
    let muted: Bool
    let bold: Bool

    init(_ text: String, x: CGFloat = 56, y: CGFloat, size: CGFloat = 34,
         right: Bool = false, muted: Bool = false, bold: Bool = false) {
        self.text = text
        self.x = x
        self.y = y
        self.size = size
        self.right = right
        self.muted = muted
        self.bold = bold
    }
}

/// A screen of a bank, a card or a wallet app, drawn once and read two ways: `observations` is what Vision
/// returns when it reads every run exactly as drawn (one box per run), for the parser's own tests; the
/// live tests in `ScreenshotOCREndToEndTests` draw the same runs into a picture and let Vision read it.
struct StatementShot {
    var width: CGFloat = 1170
    var height: CGFloat = 2200
    var dark = true
    let inks: [StatementInk]

    func font(_ ink: StatementInk) -> UIFont {
        UIFont.systemFont(ofSize: ink.size, weight: ink.bold ? .semibold : .regular)
    }

    /// Where the run is drawn, in pixels from the top left.
    func frame(of ink: StatementInk) -> CGRect {
        let measured = (ink.text as NSString).size(withAttributes: [.font: font(ink)])
        let left = ink.right ? width - ink.x - measured.width : ink.x
        return CGRect(x: left, y: ink.y + ink.size * 0.1, width: measured.width, height: ink.size * 1.05)
    }

    /// Vision's boxes: normalized, origin at the bottom left.
    var observations: [ScreenshotParser.TextObservation] {
        inks.map { ink in
            let f = frame(of: ink)
            return ScreenshotParser.TextObservation(
                text: ink.text,
                boundingBox: CGRect(x: f.minX / width, y: 1 - f.maxY / height, width: f.width / width, height: f.height / height))
        }
    }
}

/// The corpus of 2026-11-28: the bank and card screens the screenshot importer must read without ever
/// showing a wrong number. `now` is 23 Nov 2026 for every case.
enum StatementCorpus {

    /// A US bank app's feed: a running balance under each amount, dates over groups of rows, income.
    static let usFeed = StatementShot(inks: [
        StatementInk("Checking ...4821", y: 110, size: 46, bold: true),
        StatementInk("Available balance", y: 200, size: 30, muted: true),
        StatementInk("$2,340.11", y: 200, size: 30, right: true, bold: true),
        StatementInk("Nov 19, 2026", y: 330, size: 28, muted: true),
        StatementInk("NETFLIX.COM", y: 390, bold: true),
        StatementInk("$15.49", y: 390, right: true, bold: true),
        StatementInk("$2,340.11", y: 438, size: 26, right: true, muted: true),
        StatementInk("SPOTIFY USA", y: 520, bold: true),
        StatementInk("$11.99", y: 520, right: true, bold: true),
        StatementInk("$2,355.60", y: 568, size: 26, right: true, muted: true),
        StatementInk("Nov 18, 2026", y: 680, size: 28, muted: true),
        StatementInk("STARBUCKS STORE 04512", y: 740, bold: true),
        StatementInk("$5.25", y: 740, right: true, bold: true),
        StatementInk("$2,367.59", y: 788, size: 26, right: true, muted: true),
        StatementInk("STARBUCKS STORE 04512", y: 870, bold: true),
        StatementInk("$5.25", y: 870, right: true, bold: true),
        StatementInk("$2,372.84", y: 918, size: 26, right: true, muted: true),
        StatementInk("ACME INC PAYROLL", y: 1000, bold: true),
        StatementInk("+$1,850.00", y: 1000, right: true, bold: true),
        StatementInk("$2,378.09", y: 1048, size: 26, right: true, muted: true),
    ])

    /// A Canadian bank statement's table: bare numbers, one column each for money out, money in and the balance.
    static func canadianStatementRows(size: CGFloat = 24, top: CGFloat = 360, step: CGFloat = 56) -> [StatementInk] {
        let rows: [(String, String, String?, String?, String)] = [
            ("Nov 03", "NETFLIX.COM 866-579-7172 CA", "16.49", nil, "2,325.06"),
            ("Nov 05", "SPOTIFY P2A1B3C4D5", "11.99", nil, "2,313.07"),
            ("Nov 07", "ACME INC", nil, "1,850.00", "4,163.07"),
            ("Nov 10", "PLANET FITNESS BRAMPTON ON", "24.99", nil, "4,138.08"),
            ("Nov 12", "INTERAC E-TRANSFER SENT", "50.00", nil, "4,088.08"),
            ("Oct 10", "PLANET FITNESS BRAMPTON ON", "24.99", nil, "4,301.15"),
        ]
        var inks: [StatementInk] = []
        for (index, row) in rows.enumerated() {
            let y = top + CGFloat(index) * step
            inks.append(StatementInk(row.0, x: 56, y: y, size: size))
            inks.append(StatementInk(row.1, x: 210, y: y, size: size))
            if let out = row.2 { inks.append(StatementInk(out, x: 370, y: y, size: size, right: true)) }
            if let into = row.3 { inks.append(StatementInk(into, x: 210, y: y, size: size, right: true)) }
            inks.append(StatementInk(row.4, x: 56, y: y, size: size, right: true))
        }
        return inks
    }

    static func canadianStatementHeader(y: CGFloat = 300, size: CGFloat = 22) -> [StatementInk] {
        [
            StatementInk("Date", x: 56, y: y, size: size, bold: true),
            StatementInk("Description", x: 210, y: y, size: size, bold: true),
            StatementInk("Withdrawals ($)", x: 370, y: y, size: size, right: true, bold: true),
            StatementInk("Deposits ($)", x: 210, y: y, size: size, right: true, bold: true),
            StatementInk("Balance ($)", x: 56, y: y, size: size, right: true, bold: true),
        ]
    }

    static let canadianStatement = StatementShot(dark: false, inks:
        [StatementInk("Account statement", y: 120, size: 40, bold: true)]
        + canadianStatementHeader() + canadianStatementRows())

    /// The same statement cropped from its middle: no header, so nothing says which column is which.
    static let canadianStatementCrop = StatementShot(dark: false, inks: canadianStatementRows(top: 200))

    /// A US credit card statement: a transaction date and a posting date, one amount column, a payment marked CR.
    static let cardStatement: StatementShot = {
        let rows: [(String, String, String, String)] = [
            ("11/03", "11/04", "NETFLIX.COM LOS GATOS CA", "16.49"),
            ("11/05", "11/06", "SPOTIFY USA NEW YORK NY", "11.99"),
            ("11/08", "11/09", "AMZN Mktp US*2K4LP0QW3", "43.17"),
            ("11/10", "11/12", "PAYMENT - THANK YOU", "500.00CR"),
            ("11/15", "11/16", "PLANET FITNESS 800-555-0199 NY", "24.99"),
        ]
        var inks = [
            StatementInk("Transactions", y: 120, size: 40, bold: true),
            StatementInk("Trans Date", x: 56, y: 300, size: 22, bold: true),
            StatementInk("Post Date", x: 200, y: 300, size: 22, bold: true),
            StatementInk("Description", x: 340, y: 300, size: 22, bold: true),
            StatementInk("Amount ($)", x: 56, y: 300, size: 22, right: true, bold: true),
        ]
        for (index, row) in rows.enumerated() {
            let y = 360 + CGFloat(index) * 56
            inks.append(StatementInk(row.0, x: 56, y: y, size: 24))
            inks.append(StatementInk(row.1, x: 200, y: y, size: 24))
            inks.append(StatementInk(row.2, x: 340, y: y, size: 24))
            inks.append(StatementInk(row.3, x: 56, y: y, size: 24, right: true))
        }
        return StatementShot(dark: false, inks: inks)
    }()

    /// A UK bank app: "Today" and "Yesterday" over groups, times of day under rows.
    static let ukFeed = StatementShot(dark: false, inks: [
        StatementInk("Today", y: 200, size: 28, muted: true, bold: true),
        StatementInk("Netflix", y: 250, bold: true),
        StatementInk("-£10.99", y: 250, right: true),
        StatementInk("09:14 · Subscription", y: 296, size: 26, muted: true),
        StatementInk("Yesterday", y: 400, size: 28, muted: true, bold: true),
        StatementInk("Tesco Stores", y: 450, bold: true),
        StatementInk("-£32.40", y: 450, right: true),
        StatementInk("18:02", y: 496, size: 26, muted: true),
        StatementInk("Spotify", y: 570, bold: true),
        StatementInk("-£11.99", y: 570, right: true),
        StatementInk("07:55", y: 616, size: 26, muted: true),
        StatementInk("19 November", y: 720, size: 28, muted: true, bold: true),
        StatementInk("Amazon Prime", y: 770, bold: true),
        StatementInk("-£8.99", y: 770, right: true),
    ])

    /// A German bank app: the balance, dates over groups, the kind of payment under each row, a salary.
    static let germanFeed = StatementShot(inks: [
        StatementInk("Umsätze", y: 110, size: 46, bold: true),
        StatementInk("Kontostand", y: 200, size: 30, muted: true),
        StatementInk("2.341,55 €", y: 200, size: 30, right: true, bold: true),
        StatementInk("19.11.2026", y: 320, size: 28, muted: true),
        StatementInk("Netflix International B.V.", y: 370, bold: true),
        StatementInk("-13,99 €", y: 370, right: true),
        StatementInk("Lastschrift", y: 416, size: 26, muted: true),
        StatementInk("SPOTIFY AB", y: 490, bold: true),
        StatementInk("-11,99 €", y: 490, right: true),
        StatementInk("Kartenzahlung", y: 536, size: 26, muted: true),
        StatementInk("18.11.2026", y: 640, size: 28, muted: true),
        StatementInk("REWE Markt GmbH", y: 690, bold: true),
        StatementInk("-62,18 €", y: 690, right: true),
        StatementInk("Gehalt ACME GmbH", y: 800, bold: true),
        StatementInk("+2.850,00 €", y: 800, right: true),
    ])

    /// A French bank app: the bank's own descriptors in front of each name, a balance with spaces in it.
    static let frenchFeed = StatementShot(inks: [
        StatementInk("Opérations", y: 110, size: 46, bold: true),
        StatementInk("Solde", y: 200, size: 30, muted: true),
        StatementInk("1 204,33 €", y: 200, size: 30, right: true, bold: true),
        StatementInk("19 nov. 2026", y: 320, size: 28, muted: true),
        StatementInk("PRLV SEPA NETFLIX INTERNATIONAL", y: 370, size: 30, bold: true),
        StatementInk("-13,49 €", y: 370, size: 30, right: true),
        StatementInk("CARTE 18/11 SPOTIFY", y: 460, size: 30, bold: true),
        StatementInk("-11,99 €", y: 460, size: 30, right: true),
        StatementInk("VIR SEPA SALAIRE ACME", y: 550, size: 30, bold: true),
        StatementInk("+2 150,00 €", y: 550, size: 30, right: true),
    ])

    /// A balance over a service row, in Japanese, Arabic (right to left) and Spanish.
    static let japaneseBalance = StatementShot(inks: [
        StatementInk("残高", y: 200, size: 30, muted: true),
        StatementInk("¥120,000", y: 200, size: 30, right: true, bold: true),
        StatementInk("Netflix", y: 320, bold: true),
        StatementInk("¥1,490", y: 320, right: true),
    ])
    static let arabicBalance = StatementShot(inks: [
        StatementInk("الرصيد المتاح", y: 200, size: 30, right: true, muted: true),
        StatementInk("4,200.00 ر.س", y: 200, size: 30, bold: true),
        StatementInk("Netflix", y: 320, right: true, bold: true),
        StatementInk("49.99 ر.س", y: 320),
    ])
    static let spanishBalance = StatementShot(inks: [
        StatementInk("Saldo disponible", y: 200, size: 30, muted: true),
        StatementInk("1.204,33 €", y: 200, size: 30, right: true, bold: true),
        StatementInk("Spotify", y: 320, bold: true),
        StatementInk("11,99 €", y: 320, right: true),
    ])

    /// A wallet's transactions: under each row the place, then the day.
    static let walletFeed = StatementShot(inks: [
        StatementInk("Latest Transactions", y: 120, size: 40, bold: true),
        StatementInk("Netflix", y: 240, bold: true),
        StatementInk("$15.49", y: 240, right: true, bold: true),
        StatementInk("Los Gatos, CA", y: 286, size: 26, muted: true),
        StatementInk("Yesterday", y: 324, size: 26, muted: true),
        StatementInk("Planet Fitness", y: 420, bold: true),
        StatementInk("$24.99", y: 420, right: true, bold: true),
        StatementInk("Brampton, ON", y: 466, size: 26, muted: true),
        StatementInk("11/15/26", y: 504, size: 26, muted: true),
        StatementInk("Corner Gym", y: 600, bold: true),
        StatementInk("$40.00", y: 600, right: true, bold: true),
        StatementInk("Toronto, ON", y: 646, size: 26, muted: true),
        StatementInk("11/15/26", y: 684, size: 26, muted: true),
        StatementInk("Corner Gym", y: 780, bold: true),
        StatementInk("$40.00", y: 780, right: true, bold: true),
        StatementInk("Toronto, ON", y: 826, size: 26, muted: true),
        StatementInk("10/15/26", y: 864, size: 26, muted: true),
    ])

    /// A US bank's descriptors, each with its price on the same line.
    static let descriptorFeed: StatementShot = {
        let rows: [(String, String)] = [
            ("RECURRING PAYMENT AUTHORIZED ON 11/19 CORNER GYM 0042", "$40.00"),
            ("PRE-AUTHORIZED DEBIT HYDRO ONE", "$96.20"),
            ("POS PURCHASE TIM HORTONS #1234", "$4.87"),
            ("DEBIT CARD PURCHASE NETFLIX.COM", "$15.49"),
            ("ATM WITHDRAWAL", "$100.00"),
            ("INTERAC E-TRANSFER TO J SMITH", "$50.00"),
        ]
        var inks = [StatementInk("Account activity", y: 110, size: 40, bold: true)]
        for (index, row) in rows.enumerated() {
            let y = 220 + CGFloat(index) * 100
            inks.append(StatementInk(row.0, y: y, size: 28))
            inks.append(StatementInk(row.1, y: y, size: 28, right: true))
        }
        return StatementShot(inks: inks)
    }()

    /// A page of a statement as a bank's PDF prints it: small text, the bank's own lines around the table.
    static let statementPage = StatementShot(width: 1170, height: 1514, dark: false, inks: [
        StatementInk("Maple Trust Bank", y: 60, size: 30, bold: true),
        StatementInk("Everyday Chequing  ·  Account 00123-4567821", y: 104, size: 22),
        StatementInk("Statement period: Oct 1, 2026 to Nov 30, 2026", y: 136, size: 22),
        StatementInk("Opening balance", y: 190, size: 22),
        StatementInk("4,326.14", x: 56, y: 190, size: 22, right: true),
    ] + canadianStatementHeader(y: 250, size: 22) + canadianStatementRows(size: 22, top: 300, step: 44) + [
        StatementInk("Total withdrawals", x: 210, y: 600, size: 22, bold: true),
        StatementInk("128.46", x: 370, y: 600, size: 22, right: true, bold: true),
        StatementInk("Closing balance", x: 210, y: 644, size: 22, bold: true),
        StatementInk("4,088.08", x: 56, y: 644, size: 22, right: true, bold: true),
        StatementInk("Page 1 of 2", y: 1440, size: 20, muted: true),
    ])

    /// How the parser's result reads in a test log.
    static func describe(_ items: [ScreenshotParser.DetectedItem], calendar: Calendar) -> String {
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        if items.isEmpty { return "(nothing)" }
        return items.map { item in
            let amount = item.amount.map { "\($0)" } ?? "no price"
            let date = item.renewalDate.map(format.string(from:)) ?? "no date"
            let doubt = item.doubt.map { "\($0)" } ?? "none"
            return "\(item.name) | \(amount) \(item.currency) | \(date) | \(item.frequency.rawValue) | doubt \(doubt)"
                + " | periodAssumed \(item.periodAssumed) | currencyAssumed \(item.currencyAssumed)"
        }.joined(separator: " ;; ")
    }
}
