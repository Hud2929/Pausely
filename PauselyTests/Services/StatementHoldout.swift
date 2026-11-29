import CoreGraphics
import UIKit
@testable import Pausely

/// The held-out screens of 2026-11-28: ten bank, card and wallet layouts written after the parser was fixed for
/// `StatementCorpus`, to see how it reads a bank it has never seen. The texts are the coordinator's, character for
/// character and line for line; they are laid out the way the corpus lays out screens like them. `now` is 23 Nov 2026.
enum StatementHoldout {

    /// One row of a feed: its name on the left, its amount right-aligned on the same line, and the lines under the name.
    private static func row(_ name: String, _ amount: String, y: CGFloat, under: [String] = [], size: CGFloat = 34) -> [StatementInk] {
        [StatementInk(name, y: y, size: size, bold: true), StatementInk(amount, y: y, size: size, right: true)]
            + under.enumerated().map { StatementInk($1, y: y + 46 + CGFloat($0) * 38, size: 26, muted: true) }
    }

    /// H1. A US bank app with its chrome: the clock, the account's title and balance, a search field, sections, a tab bar.
    static let usBankWithChrome = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Total Checking (...4821)", y: 150, size: 46, bold: true),
        StatementInk("$3,912.40", y: 240, size: 56, bold: true),
        StatementInk("Available balance", y: 316, size: 28, muted: true),
        StatementInk("Search transactions", y: 420, size: 30, muted: true),
        StatementInk("Pending", y: 540, size: 28, muted: true),
    ] + row("NETFLIX.COM", "-$15.49", y: 600, under: ["Nov 22, 2026"]) + [
        StatementInk("Posted", y: 760, size: 28, muted: true),
    ] + row("APPLE.COM/BILL 866-712-7753 CA", "-$2.99", y: 820, under: ["Nov 20, 2026"])
      + row("Zelle payment to John Smith", "-$40.00", y: 950, under: ["Nov 19, 2026"])
      + row("PAYROLL ACME INC DIRECT DEP", "+$1,850.00", y: 1080, under: ["Nov 15, 2026"])
      + row("HULU 877-8244858 CA", "-$17.99", y: 1210, under: ["Nov 14, 2026"]) + [
        StatementInk("Accounts", x: 60, y: 2110, size: 22, muted: true),
        StatementInk("Pay & Transfer", x: 300, y: 2110, size: 22, muted: true),
        StatementInk("Plan & Track", x: 620, y: 2110, size: 22, muted: true),
        StatementInk("More", x: 990, y: 2110, size: 22, muted: true),
    ])

    /// H2. A UK bank app: a search field, three chips, days over groups, a category under each row, income.
    static let ukBankApp = StatementShot(inks: [
        StatementInk("Search", y: 150, size: 30, muted: true),
        StatementInk("All", x: 56, y: 250, size: 28),
        StatementInk("Money in", x: 180, y: 250, size: 28),
        StatementInk("Money out", x: 380, y: 250, size: 28),
        StatementInk("Saturday 21 November", y: 360, size: 28, muted: true),
    ] + row("Spotify", "£11.99", y: 420, under: ["Entertainment"])
      + row("Tesco", "£23.40", y: 550, under: ["Groceries"]) + [
        StatementInk("Friday 20 November", y: 700, size: 28, muted: true),
    ] + row("Disney Plus", "£7.99", y: 760, under: ["Entertainment"])
      + row("TfL Travel Charge", "£2.80", y: 890, under: ["Transport"])
      + row("ACME LTD", "+£2,150.00", y: 1020, under: ["Income"]))

    /// H3. A card app: charges unsigned, the payment negative.
    static let cardApp = StatementShot(inks: [
        StatementInk("Recent activity", y: 120, size: 40, bold: true),
    ] + row("OPENAI *CHATGPT SUBSCR", "$20.00", y: 240, under: ["Nov 20"])
      + row("ADOBE *CREATIVE CLOUD", "$59.99", y: 370, under: ["Nov 18"])
      + row("AMAZON PRIME*2K4LL8YH3", "$14.99", y: 500, under: ["Nov 17"])
      + row("UBER *TRIP HELP.UBER.COM", "$18.32", y: 630, under: ["Nov 16"])
      + row("PAYMENT RECEIVED - THANK YOU", "-$500.00", y: 760, under: ["Nov 15"]))

    /// H4. A UK statement page: day-first dates, columns for money out, money in and the balance.
    static let ukStatementPage: StatementShot = {
        let rows: [(String, String, String?, String?, String)] = [
            ("02/11/2026", "DD NETFLIX.COM", "10.99", nil, "1,204.33"),
            ("03/11/2026", "CARD PAYMENT TO TESCO STORES", "34.20", nil, "1,170.13"),
            ("05/11/2026", "FASTER PAYMENT ACME LTD", nil, "2,150.00", "3,320.13"),
            ("09/11/2026", "DD SKY DIGITAL", "46.00", nil, "3,274.13"),
            ("12/11/2026", "SO MR A LANDLORD RENT", "950.00", nil, "2,324.13"),
        ]
        var inks = [
            StatementInk("Your transactions", y: 120, size: 40, bold: true),
            StatementInk("Date", x: 56, y: 300, size: 22, bold: true),
            StatementInk("Description", x: 230, y: 300, size: 22, bold: true),
            StatementInk("Money out", x: 370, y: 300, size: 22, right: true, bold: true),
            StatementInk("Money in", x: 210, y: 300, size: 22, right: true, bold: true),
            StatementInk("Balance", x: 56, y: 300, size: 22, right: true, bold: true),
        ]
        for (index, row) in rows.enumerated() {
            let y = 360 + CGFloat(index) * 56
            inks.append(StatementInk(row.0, x: 56, y: y, size: 24))
            inks.append(StatementInk(row.1, x: 230, y: y, size: 24))
            if let out = row.2 { inks.append(StatementInk(out, x: 370, y: y, size: 24, right: true)) }
            if let into = row.3 { inks.append(StatementInk(into, x: 210, y: y, size: 24, right: true)) }
            inks.append(StatementInk(row.4, x: 56, y: y, size: 24, right: true))
        }
        return StatementShot(dark: false, inks: inks)
    }()

    /// H5. An Australian bank app: days over groups, the bank's descriptors, a pending charge, a salary.
    static let australianBankApp = StatementShot(inks: [
        StatementInk("Mon 16 Nov", y: 200, size: 28, muted: true),
    ] + row("PENDING - Spotify P1A2B3 Sydney AU", "-$13.99", y: 260, size: 32)
      + row("Netflix.com Melbourne AU", "-$18.99", y: 360, size: 32)
      + row("Salary ACME PTY LTD", "+$3,200.00", y: 460, size: 32) + [
        StatementInk("Sun 15 Nov", y: 580, size: 28, muted: true),
    ] + row("Woolworths 1234 Parramatta NS", "-$86.40", y: 640, size: 32)
      + row("Direct Debit 123456 AHM HEALTH", "-$112.35", y: 740, size: 32))

    /// H6. A Japanese card statement: one line per row, the date, the name beside it, the amount in yen.
    static let japaneseCardStatement: StatementShot = {
        let rows: [(String, String, String)] = [
            ("2026/11/20", "NETFLIX.COM", "1,490円"),
            ("2026/11/18", "SPOTIFY", "980円"),
            ("2026/11/15", "セブン-イレブン", "648円"),
            ("2026/11/10", "AMAZON PRIME", "600円"),
        ]
        var inks = [StatementInk("ご利用明細", y: 120, size: 40, bold: true)]
        for (index, row) in rows.enumerated() {
            let y = 260 + CGFloat(index) * 90
            inks.append(StatementInk(row.0, x: 56, y: y, size: 30))
            inks.append(StatementInk(row.1, x: 300, y: y, size: 30))
            inks.append(StatementInk(row.2, x: 56, y: y, size: 30, right: true))
        }
        return StatementShot(inks: inks)
    }()

    /// H7. A Mexican bank app: days over groups, a salary, a transfer to a person.
    static let mexicanBankApp = StatementShot(inks: [
        StatementInk("Movimientos", y: 120, size: 46, bold: true),
        StatementInk("20 nov", y: 240, size: 28, muted: true),
    ] + row("NETFLIX MEXICO", "-$219.00", y: 300)
      + row("SPOTIFY MEXICO", "-$129.00", y: 400) + [
        StatementInk("19 nov", y: 520, size: 28, muted: true),
    ] + row("OXXO GAS QUERETARO", "-$600.00", y: 580)
      + row("NOMINA ACME SA DE CV", "+$18,500.00", y: 680)
      + row("SPEI ENVIADO JUAN PEREZ", "-$1,500.00", y: 780))

    /// H8. A fintech app: a real minus sign (U+2212), times under rows, a foreign amount under one of them, a top-up.
    static let fintechApp = StatementShot(inks:
        row("Spotify", "\u{2212}£11.99", y: 200, under: ["20 Nov, 09:14"])
      + row("ChatGPT", "\u{2212}£15.72", y: 340, under: ["19 Nov, 18:02 · $20.00"])
      + row("Uber", "\u{2212}£8.40", y: 480, under: ["18 Nov, 23:51"])
      + row("Top-up from •• 4821", "+£200.00", y: 620, under: ["18 Nov, 08:00"]))

    /// H9. A bank's upcoming payments: due dates still to come and how often each one is paid.
    static let upcomingPayments = StatementShot(inks: [
        StatementInk("Upcoming payments", y: 120, size: 40, bold: true),
    ] + row("Netflix", "$15.49", y: 240, under: ["Due Dec 19 · Monthly"])
      + row("Spotify", "$11.99", y: 370, under: ["Due Dec 5 · Monthly"])
      + row("Car insurance", "$142.00", y: 500, under: ["Due Dec 1 · Monthly"])
      + row("Gym membership", "$480.00", y: 630, under: ["Due Jan 4 · Yearly"]))

    /// H10. A wallet's activity: a status word under each row, money from a person, a refund.
    static let walletActivity = StatementShot(inks: [
        StatementInk("Activity", y: 120, size: 40, bold: true),
    ] + row("Netflix.com", "-$15.49", y: 240, under: ["Nov 19 . Automatic Payment"])
      + row("Spotify USA", "-$11.99", y: 370, under: ["Nov 19 . Automatic Payment"])
      + row("eBay - sneakerhub", "-$84.00", y: 500, under: ["Nov 17 . Payment"])
      + row("John Smith", "+$25.00", y: 630, under: ["Nov 16 . Money Received"])
      + row("Refund from Adobe", "+$59.99", y: 760, under: ["Nov 12 . Refund"]))

    // MARK: - The second held-out batch (2026-11-28)

    /// A statement table: the day, the words, and one or two right-aligned columns of amounts under their headers.
    private static func table(title: String, header: [StatementInk], rows: [(String, String, String?, String?)],
                              wordsX: CGFloat, firstColumn: CGFloat, secondColumn: CGFloat) -> StatementShot {
        var inks = [StatementInk(title, y: 120, size: 40, bold: true)] + header
        for (index, row) in rows.enumerated() {
            let y = 360 + CGFloat(index) * 56
            inks.append(StatementInk(row.0, x: 56, y: y, size: 24))
            inks.append(StatementInk(row.1, x: wordsX, y: y, size: 24))
            if let first = row.2 { inks.append(StatementInk(first, x: firstColumn, y: y, size: 24, right: true)) }
            if let second = row.3 { inks.append(StatementInk(second, x: secondColumn, y: y, size: 24, right: true)) }
        }
        return StatementShot(dark: false, inks: inks)
    }

    /// B1. A German statement table: the booking day, the words, one column of signed amounts.
    static let germanStatementTable = table(title: "Kontoauszug", header: [
        StatementInk("Buchungstag", x: 56, y: 300, size: 22, bold: true),
        StatementInk("Verwendungszweck", x: 230, y: 300, size: 22, bold: true),
        StatementInk("Betrag (EUR)", x: 56, y: 300, size: 22, right: true, bold: true),
    ], rows: [
        ("02.11.2026", "SEPA-Lastschrift NETFLIX INTERNATIONAL B.V.", "-13,99", nil),
        ("04.11.2026", "Kartenzahlung REWE SAGT DANKE 4711", "-42,10", nil),
        ("06.11.2026", "SEPA-Lastschrift Spotify AB", "-10,99", nil),
        ("15.11.2026", "Gehalt ACME GMBH", "+2.850,00", nil),
        ("18.11.2026", "Dauerauftrag Miete Max Mustermann", "-780,00", nil),
    ], wordsX: 230, firstColumn: 56, secondColumn: 56)

    /// B2. A French statement: days without a year, a column for debits and one for credits.
    static let frenchStatementTable = table(title: "Relevé de compte", header: [
        StatementInk("Date", x: 56, y: 300, size: 22, bold: true),
        StatementInk("Libellé", x: 200, y: 300, size: 22, bold: true),
        StatementInk("Débit", x: 260, y: 300, size: 22, right: true, bold: true),
        StatementInk("Crédit", x: 56, y: 300, size: 22, right: true, bold: true),
    ], rows: [
        ("02/11", "PRLV SEPA NETFLIX INTERNATIONAL", "13,49", nil),
        ("05/11", "CB CARREFOUR CITY 03/11", "27,80", nil),
        ("07/11", "VIR SEPA ACME SAS SALAIRE", nil, "2 450,00"),
        ("10/11", "PRLV SEPA DEEZER PREMIUM", "11,99", nil),
        ("14/11", "PRLV SEPA EDF FACTURE", "64,00", nil),
    ], wordsX: 200, firstColumn: 260, secondColumn: 56)

    /// B3. A US bank: one line a row, the day first with no year, money out in parentheses.
    static let usParenthesesFeed: StatementShot = {
        let rows: [(String, String, String)] = [
            ("Nov 21", "HBO MAX", "($15.99)"),
            ("Nov 20", "COSTCO WHSE #0482", "($212.47)"),
            ("Nov 19", "VENMO PAYMENT 1029384756", "($30.00)"),
            ("Nov 18", "DIRECT DEPOSIT ACME CORP", "$1,850.00"),
            ("Nov 17", "PELOTON MEMBERSHIP", "($44.00)"),
        ]
        var inks = [StatementInk("Transactions", y: 120, size: 40, bold: true)]
        for (index, row) in rows.enumerated() {
            let y = 240 + CGFloat(index) * 90
            inks.append(StatementInk(row.0, x: 56, y: y, size: 30, muted: true))
            inks.append(StatementInk(row.1, x: 220, y: y, size: 30, bold: true))
            inks.append(StatementInk(row.2, x: 56, y: y, size: 30, right: true))
        }
        return StatementShot(inks: inks)
    }()

    /// B4. An Indian bank app: the bank's channel and the payee's address around the name, Dr and Cr after the amount.
    static let indianBankApp = StatementShot(inks: [
        StatementInk("Recent transactions", y: 120, size: 40, bold: true),
        StatementInk("22 Nov 2026", y: 240, size: 28, muted: true),
    ] + row("UPI/NETFLIX COM/netflix@icici", "₹649.00 Dr", y: 300, size: 30)
      + row("UPI/SWIGGY/swiggy@ybl", "₹412.00 Dr", y: 400, size: 30) + [
        StatementInk("20 Nov 2026", y: 520, size: 28, muted: true),
    ] + row("NEFT ACME PVT LTD SALARY", "₹1,25,000.00 Cr", y: 580, size: 30)
      + row("ACH D- SPOTIFY INDIA", "₹119.00 Dr", y: 680, size: 30)
      + row("ATM WDL MG ROAD", "₹5,000.00 Dr", y: 780, size: 30))

    /// B5. An Arabic bank app, right to left: names at the right, amounts at the left.
    static let arabicBankApp = StatementShot(inks: [
        StatementInk("العمليات", y: 120, size: 40, right: true, bold: true),
        StatementInk("٢٠ نوفمبر ٢٠٢٦", y: 240, size: 28, right: true, muted: true),
        StatementInk("Netflix", y: 300, right: true, bold: true),
        StatementInk("-٤٩٫٠٠ ر.س", y: 300),
        StatementInk("شاهد VIP", y: 400, right: true, bold: true),
        StatementInk("-٢٩٫٠٠ ر.س", y: 400),
        StatementInk("١٩ نوفمبر ٢٠٢٦", y: 520, size: 28, right: true, muted: true),
        StatementInk("راتب شركة أكمي", y: 580, right: true, bold: true),
        StatementInk("+١٢٬٥٠٠٫٠٠ ر.س", y: 580),
        StatementInk("هايبر بنده", y: 680, right: true, bold: true),
        StatementInk("-٢٣٠٫٥٠ ر.س", y: 680),
    ])

    /// B6. One screen with a price rise and a weekly charge: the same services on several days.
    static let priceRiseAndWeekly = StatementShot(inks: [
        StatementInk("Nov 20, 2026", y: 200, size: 28, muted: true),
    ] + row("NETFLIX.COM", "-$17.99", y: 260) + [
        StatementInk("Nov 13, 2026", y: 380, size: 28, muted: true),
    ] + row("CRUNCHYROLL *MEMBERSHIP", "-$7.99", y: 440)
      + row("BLUE APRON WEEKLY", "-$69.93", y: 540) + [
        StatementInk("Nov 6, 2026", y: 660, size: 28, muted: true),
    ] + row("BLUE APRON WEEKLY", "-$69.93", y: 720) + [
        StatementInk("Oct 30, 2026", y: 840, size: 28, muted: true),
    ] + row("BLUE APRON WEEKLY", "-$69.93", y: 900) + [
        StatementInk("Oct 20, 2026", y: 1020, size: 28, muted: true),
    ] + row("NETFLIX.COM", "-$15.49", y: 1080))

    // MARK: - The third held-out batch (2026-11-28)

    /// C1. A Spanish bank app: today and yesterday over groups, the bank's words in front of each name, a salary.
    static let spanishBankApp = StatementShot(inks: [
        StatementInk("Movimientos", y: 120, size: 46, bold: true),
        StatementInk("Hoy", y: 240, size: 28, muted: true),
    ] + row("RECIBO NETFLIX INTERNATIONAL B.V.", "-12,99 €", y: 300, size: 30)
      + row("COMPRA TARJ. MERCADONA VALENCIA", "-54,30 €", y: 400, size: 30) + [
        StatementInk("Ayer", y: 520, size: 28, muted: true),
    ] + row("ADEUDO SPOTIFY AB", "-10,99 €", y: 580, size: 30)
      + row("BIZUM ENVIADO A MARIA", "-20,00 €", y: 680, size: 30)
      + row("NOMINA ACME SL", "+1.950,00 €", y: 780, size: 30))

    /// C2. A Japanese bank's account activity: days over groups, names in katakana, a cash machine, a salary.
    static let japaneseBankActivity = StatementShot(inks: [
        StatementInk("入出金明細", y: 120, size: 40, bold: true),
        StatementInk("11月20日", y: 240, size: 28, muted: true),
    ] + row("ネットフリックス", "-1,490円", y: 300)
      + row("セブン銀行ATM", "-10,000円", y: 400) + [
        StatementInk("11月18日", y: 520, size: 28, muted: true),
    ] + row("給与 カ）アクメ", "+285,000円", y: 580)
      + row("SPOTIFY AB", "-980円", y: 680)
      + row("アマゾンプライム", "-600円", y: 780))

    /// C3. A UK card's transactions: the day, the merchant's descriptor, the amount, a payment marked CR.
    static let ukCardTable = table(title: "Recent transactions", header: [
        StatementInk("Date", x: 56, y: 300, size: 22, bold: true),
        StatementInk("Description", x: 200, y: 300, size: 22, bold: true),
        StatementInk("Amount", x: 56, y: 300, size: 22, right: true, bold: true),
    ], rows: [
        ("21 Nov", "AMAZON PRIME*AB12CD3 AMZN.CO.UK/PM", "£8.99", nil),
        ("20 Nov", "NOW TV MEMBERSHIP LONDON", "£9.99", nil),
        ("19 Nov", "TESCO STORES 2041 LEEDS", "£31.75", nil),
        ("17 Nov", "PAYMENT RECEIVED - THANK YOU", "£250.00 CR", nil),
        ("15 Nov", "AUDIBLE UK ADBL.CO/PYMT", "£7.99", nil),
    ], wordsX: 200, firstColumn: 56, secondColumn: 56)

    /// C4. A Canadian bank app: the bank's words in front of each name, unmarked charges, money received with a "+".
    static let canadianBankApp = StatementShot(inks: [
        StatementInk("Chequing 1234-567", y: 120, size: 40, bold: true),
        StatementInk("Nov 20", y: 240, size: 28, muted: true),
    ] + row("PREAUTHORIZED DEBIT ROGERS WIRELESS", "$85.00", y: 300, size: 30)
      + row("MISC PAYMENT NETFLIX.COM", "$16.49", y: 400, size: 30) + [
        StatementInk("Nov 19", y: 520, size: 28, muted: true),
    ] + row("E-TRANSFER RECEIVED JANE DOE", "+$120.00", y: 580, size: 30)
      + row("POS PURCHASE TIM HORTONS #1234", "$4.87", y: 680, size: 30) + [
        StatementInk("Nov 18", y: 800, size: 28, muted: true),
    ] + row("PREAUTHORIZED DEBIT GOODLIFE FITNESS", "$34.99", y: 860, size: 30))

    /// C5. A German bank's standing orders and direct debits: how often and the next day under each.
    static let germanStandingOrders = StatementShot(inks: [
        StatementInk("Daueraufträge & Lastschriften", y: 120, size: 40, bold: true),
    ] + row("Netflix", "13,99 €", y: 240, under: ["Monatlich · Nächste Abbuchung 02.12.2026"])
      + row("Spotify", "10,99 €", y: 370, under: ["Monatlich · Nächste Abbuchung 06.12.2026"])
      + row("ADAC Mitgliedschaft", "54,00 €", y: 500, under: ["Jährlich · Nächste Abbuchung 15.01.2027"]))

    /// C6. A US bank app that marks nothing: money in and money out differ only by colour, which is not in the text.
    static let unmarkedUSFeed = StatementShot(inks: [
        StatementInk("Nov 21, 2026", y: 200, size: 28, muted: true),
    ] + row("YOUTUBE PREMIUM", "$13.99", y: 260) + [
        StatementInk("Nov 20, 2026", y: 380, size: 28, muted: true),
    ] + row("MOBILE DEPOSIT", "$500.00", y: 440)
      + row("INTEREST PAYMENT", "$0.42", y: 540) + [
        StatementInk("Nov 19, 2026", y: 660, size: 28, muted: true),
    ] + row("DISNEY PLUS", "$7.99", y: 720)
      + row("WHOLEFDS MKT 10234", "$64.12", y: 820))

    // MARK: - The fourth held-out batch (2026-11-28)

    /// D1. A US credit union: bare numbers with a minus after each charge, the bank's words in front of each name.
    static let creditUnion = StatementShot(inks: [
        StatementInk("Share Draft 0001", y: 120, size: 40, bold: true),
        StatementInk("11/21/2026", y: 240, size: 28, muted: true),
    ] + row("ACH Debit - PARAMOUNT+", "15.99-", y: 300, size: 30)
      + row("Debit Card - SHELL OIL 57444", "41.20-", y: 400, size: 30) + [
        StatementInk("11/20/2026", y: 520, size: 28, muted: true),
    ] + row("ACH Credit - ACME PAYROLL", "1,850.00", y: 580, size: 30)
      + row("ACH Debit - GEICO AUTO INS", "126.40-", y: 680, size: 30) + [
        StatementInk("11/13/2026", y: 800, size: 28, muted: true),
    ] + row("ACH Debit - NYTIMES*NYTIMES DISC", "17.00-", y: 860, size: 30))

    /// D2. A UK bank app: how and to whom under each row, a payment from a person.
    static let ukAppWithReferences = StatementShot(inks: [
        StatementInk("Today", y: 200, size: 28, muted: true),
    ] + row("Netflix", "-£10.99", y: 260, under: ["Direct Debit · Ref NETFLIX.COM"])
      + row("Pret A Manger", "-£4.75", y: 390, under: ["Contactless"]) + [
        StatementInk("Yesterday", y: 520, size: 28, muted: true),
    ] + row("Vodafone Ltd", "-£22.00", y: 580, under: ["Direct Debit · Ref 7001234567"])
      + row("Jane Doe", "+£150.00", y: 710, under: ["Faster payment · Ref rent share"]) + [
        StatementInk("Sat 21 Nov", y: 840, size: 28, muted: true),
    ] + row("Xbox Game Pass Ultimate", "-£14.99", y: 900, under: ["Card subscription"]))

    /// D3. A French bank app: today, yesterday and a day over groups, the kind of payment under each row.
    static let frenchAppWithKinds = StatementShot(inks: [
        StatementInk("Opérations", y: 120, size: 46, bold: true),
        StatementInk("Aujourd'hui", y: 240, size: 28, muted: true),
    ] + row("NETFLIX.COM", "-13,49 €", y: 300, under: ["Paiement par carte"]) + [
        StatementInk("Hier", y: 430, size: 28, muted: true),
    ] + row("PRLV FREE MOBILE", "-19,99 €", y: 490, under: ["Prélèvement"])
      + row("BOULANGERIE PAUL PARIS 11", "-6,40 €", y: 620, under: ["Paiement par carte"]) + [
        StatementInk("21 novembre", y: 750, size: 28, muted: true),
    ] + row("VIREMENT DE M DUPONT", "+300,00 €", y: 810, under: ["Virement reçu"])
      + row("CANAL+ ABONNEMENT", "-27,99 €", y: 940, under: ["Prélèvement"]))

    /// D4. An account that holds several currencies: each amount in its own, a conversion between two of them.
    static let severalCurrencies = StatementShot(inks: [
        StatementInk("Transactions", y: 120, size: 40, bold: true),
    ] + row("Spotify", "11.99 USD", y: 240, under: ["20 Nov · Card payment"])
      + row("Adobe", "24.99 EUR", y: 370, under: ["19 Nov · Card payment"]) + [
        StatementInk("Converted 500.00 GBP to 627.40 USD", y: 500, bold: true),
        StatementInk("18 Nov · Conversion", y: 546, size: 26, muted: true),
    ] + row("Deliveroo", "18.40 GBP", y: 630, under: ["18 Nov · Card payment"]))

    /// D5. A Saudi bank app, right to left: Latin digits, the money's code in front of the amount and the sign after it.
    static let saudiBankApp = StatementShot(inks: [
        StatementInk("العمليات الأخيرة", y: 120, size: 40, right: true, bold: true),
        StatementInk("22 نوفمبر 2026", y: 240, size: 28, right: true, muted: true),
        StatementInk("NETFLIX.COM", y: 300, right: true, bold: true), StatementInk("SAR 49.00-", y: 300),
        StatementInk("مطعم البيك", y: 400, right: true, bold: true), StatementInk("SAR 38.00-", y: 400),
        StatementInk("20 نوفمبر 2026", y: 520, size: 28, right: true, muted: true),
        StatementInk("STC PAY TOPUP", y: 580, right: true, bold: true), StatementInk("SAR 100.00+", y: 580),
        StatementInk("SPOTIFY AB", y: 680, right: true, bold: true), StatementInk("SAR 21.99-", y: 680),
        StatementInk("يوتيوب بريميوم", y: 780, right: true, bold: true), StatementInk("SAR 26.99-", y: 780),
    ])

    /// D6. A card's activity across the new year: days with no year, the newest first.
    static let acrossTheNewYear: StatementShot = {
        let rows: [(String, String, String)] = [
            ("Jan 3", "ICLOUD+ 2TB", "$9.99"), ("Dec 28", "DROPBOX*ANNUAL PLAN", "$119.88"),
            ("Dec 12", "NYT COOKING", "$5.00"), ("Nov 30", "UBER EATS", "$23.10"),
        ]
        var inks = [StatementInk("Card activity", y: 120, size: 40, bold: true)]
        for (index, row) in rows.enumerated() {
            let y = 240 + CGFloat(index) * 90
            inks.append(StatementInk(row.0, x: 56, y: y, size: 30, muted: true))
            inks.append(StatementInk(row.1, x: 220, y: y, size: 30, bold: true))
            inks.append(StatementInk(row.2, x: 56, y: y, size: 30, right: true))
        }
        return StatementShot(inks: inks)
    }()

    // MARK: - The fifth held-out batch (2026-11-28): screens as mainstream apps draw them, furniture and all

    /// A label at the left and its figure at the right, on one line.
    private static func labelled(_ label: String, _ figure: String, y: CGFloat, size: CGFloat = 30) -> [StatementInk] {
        [StatementInk(label, y: y, size: size), StatementInk(figure, y: y, size: size, right: true)]
    }

    /// A tab bar along the bottom: one run a tab.
    private static func tabs(_ names: [String]) -> [StatementInk] {
        names.enumerated().map { StatementInk($1, x: 60 + CGFloat($0) * 300, y: 2110, size: 22, muted: true) }
    }

    /// E1. A credit card's home screen: balances and dates above the list, a pending label, a tab bar.
    static let creditCardHome = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Cash Rewards Card", y: 150, size: 44, bold: true),
    ] + labelled("Total Balance", "$1,204.33", y: 260) + labelled("Minimum Payment Due", "$35.00", y: 320)
      + labelled("Payment Due Date", "Dec 15", y: 380) + labelled("Available Credit", "$3,795.67", y: 440) + [
        StatementInk("Recent Activity", y: 560, size: 34, bold: true),
        StatementInk("Pending", y: 630, size: 24, muted: true),
    ] + row("SPOTIFY USA", "$11.99", y: 690, under: ["Nov 22"])
      + row("APPLE.COM/BILL", "$9.99", y: 820, under: ["Nov 20"])
      + row("TRADER JOE S #552", "$48.17", y: 950, under: ["Nov 19"])
      + row("ONLINE PAYMENT - THANK YOU", "-$300.00", y: 1080, under: ["Nov 15"])
      + tabs(["Home", "Membership", "Offers", "Account"]))

    /// One row with its initial in a circle: the letter is its own short run at the far left.
    private static func initialled(_ initial: String, _ name: String, _ amount: String, y: CGFloat, under: [String] = []) -> [StatementInk] {
        [StatementInk(initial, x: 56, y: y, size: 30, bold: true), StatementInk(name, x: 140, y: y, bold: true),
         StatementInk(amount, y: y, right: true)]
            + under.map { StatementInk($0, x: 140, y: y + 46, size: 26, muted: true) }
    }

    /// E2. A UK bank app: the balance large and centred, what was spent, initials, a day's total beside each day.
    static let ukAppWithInitials = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("£1,482.16", x: 400, y: 180, size: 64, bold: true),
        StatementInk("Personal Account", x: 440, y: 280, size: 28, muted: true),
    ] + labelled("Spent this month", "£1,204.50", y: 400) + labelled("Left to spend", "£295.50", y: 460) + [
        StatementInk("Today", y: 580, size: 28, muted: true), StatementInk("-£16.98", y: 580, size: 28, right: true, muted: true),
    ] + initialled("N", "Netflix", "-£10.99", y: 650)
      + initialled("T", "Tesco", "-£5.99", y: 750) + [
        StatementInk("Yesterday", y: 870, size: 28, muted: true), StatementInk("-£45.00", y: 870, size: 28, right: true, muted: true),
    ] + initialled("G", "Gym Group", "-£24.99", y: 940, under: ["Direct Debit"])
      + initialled("J", "John Lewis", "-£20.01", y: 1070)
      + tabs(["Home", "Trends", "Payments", "Help"]))

    /// E3. A money app: the amount in the card's own currency, small and muted, under the charge it paid for.
    static let moneyAppForeignAmount = StatementShot(inks: [
        StatementInk("Transactions", y: 120, size: 40, bold: true),
    ] + row("Spotify", "-£11.99", y: 240, under: ["20 Nov, 09:14"])
      + row("OpenAI", "-£15.72", y: 380, under: ["19 Nov, 18:02"]) + [
        StatementInk("-$20.00", y: 426, size: 24, right: true, muted: true),
    ] + row("Amazon", "-£32.10", y: 520, under: ["18 Nov, 12:30"])
      + row("Salary", "+£2,150.00", y: 660, under: ["15 Nov, 07:00"]) + [
        StatementInk("See all", y: 820, size: 30),
    ])

    /// E4. A Canadian bank's account screen: balances above the list, names cut off with an ellipsis, a tab bar.
    static let canadianCutOffNames = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Everyday Chequing", y: 150, size: 44, bold: true),
    ] + labelled("Balance", "$2,481.07", y: 260) + labelled("Available", "$2,481.07", y: 320)
      + labelled("Overdraft limit", "$500.00", y: 380) + [
        StatementInk("Nov 21, 2026", y: 500, size: 28, muted: true),
    ] + row("NETFLIX.COM  86657\u{2026}", "$16.49", y: 560, size: 30)
      + row("SEND E-TFR ***Abc", "$50.00", y: 660, size: 30) + [
        StatementInk("Nov 20, 2026", y: 780, size: 28, muted: true),
    ] + row("DISNEY PLUS  Burba\u{2026}", "$13.99", y: 840, size: 30)
      + row("PAYROLL DEPOSIT ACM\u{2026}", "$1,850.00", y: 940, size: 30) + [
        StatementInk("Nov 19, 2026", y: 1060, size: 28, muted: true),
    ] + row("BELL MOBILITY  PRE-AU\u{2026}", "$72.32", y: 1120, size: 30)
      + tabs(["Accounts", "Transfers", "Bills", "More"]))

    /// E5. A US card's recent transactions: balance and rewards above, a day line above each row, "Pending" beside one.
    static let usCardRecent = StatementShot(inks: [
        StatementInk("Rewards Card ...1234", y: 120, size: 40, bold: true),
    ] + labelled("Current Balance", "$842.19", y: 230) + labelled("Rewards", "$36.41", y: 290) + [
        StatementInk("Recent Transactions", y: 410, size: 34, bold: true),
        StatementInk("Nov 22", y: 500, size: 26, muted: true), StatementInk("Pending", x: 200, y: 500, size: 26, muted: true),
    ] + row("HULU", "$17.99", y: 550) + [
        StatementInk("Nov 21", y: 660, size: 26, muted: true),
    ] + row("AMZN Mktp US*2K4LL8YH3", "$23.45", y: 710) + [
        StatementInk("Nov 20", y: 820, size: 26, muted: true),
    ] + row("PLANET FIT CLUB FEE", "$15.00", y: 870) + [
        StatementInk("Nov 18", y: 980, size: 26, muted: true),
    ] + row("CARD AUTOPAY PYMT", "-$250.00", y: 1030) + [
        StatementInk("View More Transactions", y: 1160, size: 30),
    ])

    /// E6. A German bank app: the account number and balance above the list, pending and booked headers, the kind of
    /// payment and its day under each row.
    static let germanAppWithIBAN = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Girokonto", y: 150, size: 44, bold: true),
        StatementInk("DE12 3456 7890 1234 5678 90", y: 220, size: 26, muted: true),
        StatementInk("2.341,55 EUR", y: 290, size: 56, bold: true),
        StatementInk("Umsätze", y: 420, size: 34, bold: true), StatementInk("Suchen", y: 420, size: 30, right: true),
        StatementInk("Vorgemerkt", y: 500, size: 24, muted: true),
    ] + row("NETFLIX INTERNATIONAL B.V.", "-13,99 EUR", y: 550, under: ["Lastschrift"]) + [
        StatementInk("Gebucht", y: 680, size: 24, muted: true),
    ] + row("REWE Markt GmbH", "-42,10 EUR", y: 730, under: ["Kartenzahlung · 21.11."])
      + row("Telekom Deutschland GmbH", "-39,95 EUR", y: 860, under: ["Lastschrift · 20.11."])
      + row("Lohn/Gehalt ACME GmbH", "+2.850,00 EUR", y: 990, under: ["Gutschrift · 15.11."]))
}

extension StatementShot {
    /// The screen drawn as `ScreenshotOCREndToEndTests` draws the corpus: one pixel a point, the same inks and greys.
    func picture() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            (dark ? UIColor(white: 0.06, alpha: 1) : UIColor.white).setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            for ink in inks {
                let color: UIColor = dark
                    ? (ink.muted ? UIColor(white: 0.68, alpha: 1) : UIColor(white: 0.96, alpha: 1))
                    : (ink.muted ? UIColor(white: 0.35, alpha: 1) : UIColor(white: 0.08, alpha: 1))
                let attributes: [NSAttributedString.Key: Any] = [.font: font(ink), .foregroundColor: color]
                let text = ink.text as NSString
                let measured = text.size(withAttributes: attributes)
                text.draw(at: CGPoint(x: ink.right ? width - ink.x - measured.width : ink.x, y: ink.y), withAttributes: attributes)
            }
        }
    }
}
