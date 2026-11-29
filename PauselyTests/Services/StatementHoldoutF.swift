import CoreGraphics
@testable import Pausely

/// The sixth held-out batch (2026-11-28, F1 to F6): six screens with the figures an app draws around its list, the
/// coordinator's texts character for character, each run where the app puts it. `now` is Monday 23 Nov 2026.
extension StatementHoldout {

    /// A feed row: the name and its amount on one line, the lines under the name, and a small figure at the right of the
    /// first of them (a card's cash back, "2%").
    private static func feedRow(_ name: String, _ amount: String, y: CGFloat, under: [String] = [], beside: String? = nil) -> [StatementInk] {
        [StatementInk(name, y: y, size: 32, bold: true), StatementInk(amount, y: y, size: 32, right: true)]
            + under.enumerated().map { StatementInk($1, y: y + 46 + CGFloat($0) * 38, size: 26, muted: true) }
            + (beside.map { [StatementInk($0, y: y + 48, size: 22, right: true, muted: true)] } ?? [])
    }

    /// A label on the left and its figure at the right of the same line.
    private static func figure(_ label: String, _ value: String, y: CGFloat, size: CGFloat = 28, muted: Bool = false) -> [StatementInk] {
        [StatementInk(label, y: y, size: size, muted: muted), StatementInk(value, y: y, size: size, right: true, muted: muted)]
    }

    /// F1. A phone wallet's card screen: the balance and what is available, the payment's day, a cash-back figure under
    /// each amount, the town and the day under each name.
    static let walletCard = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Card Balance", y: 160, size: 30), StatementInk("$842.19", y: 150, size: 40, right: true, bold: true),
        StatementInk("$4,157.81 Available", y: 210, size: 26, muted: true),
    ] + figure("Payment Due", "Dec 31", y: 290) + [
        StatementInk("Latest Transactions", y: 410, size: 34, bold: true),
    ] + feedRow("Spotify", "$11.99", y: 480, under: ["New York, NY", "Yesterday"], beside: "2%")
      + feedRow("Whole Foods Market", "$64.12", y: 640, under: ["Austin, TX", "Saturday"], beside: "2%")
      + feedRow("Apple Services", "$9.99", y: 800, under: ["Cupertino, CA", "11/20/26"], beside: "3%")
      + feedRow("Payment", "+$300.00", y: 960, under: ["From Checking (••1234)", "11/15/26"]))

    /// F2. A US card statement's first page, printed on white: the account summary box, then the activity under its
    /// column header, payments and purchases under their own sub-headers.
    static let usCardStatementPage: StatementShot = {
        var inks = [StatementInk("ACCOUNT SUMMARY", y: 100, size: 28, bold: true)]
        let summary = [("Previous Balance", "$1,204.33"), ("Payment, Credits", "-$300.00"), ("Purchases", "+$412.18"),
                       ("Fees Charged", "$0.00"), ("Interest Charged", "$0.00"), ("New Balance", "$1,316.51"),
                       ("Minimum Payment Due", "$35.00"), ("Payment Due Date", "12/15/26")]
        for (index, line) in summary.enumerated() { inks += figure(line.0, line.1, y: 160 + CGFloat(index) * 44, size: 24) }
        inks += [StatementInk("ACCOUNT ACTIVITY", y: 560, size: 28, bold: true),
                 StatementInk("Date of Transaction", x: 56, y: 620, size: 20, bold: true),
                 StatementInk("Merchant Name or Transaction Description", x: 300, y: 620, size: 20, bold: true),
                 StatementInk("$ Amount", x: 56, y: 620, size: 20, right: true, bold: true),
                 StatementInk("PAYMENTS AND OTHER CREDITS", y: 680, size: 22, bold: true)]
        func activity(_ day: String, _ words: String, _ amount: String, y: CGFloat) -> [StatementInk] {
            [StatementInk(day, x: 56, y: y, size: 24), StatementInk(words, x: 300, y: y, size: 24),
             StatementInk(amount, x: 56, y: y, size: 24, right: true)]
        }
        inks += activity("11/15", "Payment Thank You - Web", "-300.00", y: 730)
        inks += [StatementInk("PURCHASE", y: 800, size: 22, bold: true)]
        inks += activity("11/03", "NETFLIX.COM NETFLIX.COM CA", "15.49", y: 850)
        inks += activity("11/05", "SPOTIFY USA 877-7781161 NY", "11.99", y: 900)
        inks += activity("11/09", "SHELL OIL 57444110 AUSTIN TX", "48.20", y: 950)
        inks += activity("11/12", "NYTIMES*NYTIMES DISC 800-698-4637 NY", "17.00", y: 1000)
        return StatementShot(dark: false, inks: inks)
    }()

    /// F3. A UK bank's account screen: the sort code and account number, the balance large, what is available beside its
    /// label, the month's money in and out as two tiles, a day over each group, the payment's code under each row.
    static let ukAccountScreen = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Current Account", y: 140, size: 40, bold: true),
        StatementInk("12-34-56  12345678", y: 200, size: 26, muted: true),
        StatementInk("£1,482.16", y: 260, size: 64, bold: true),
        StatementInk("Available balance", y: 360, size: 26, muted: true), StatementInk("£1,982.16", x: 300, y: 360, size: 26, muted: true),
        StatementInk("includes £500.00 arranged overdraft", y: 400, size: 24, muted: true),
        StatementInk("November", y: 500, size: 32, bold: true),
        StatementInk("Money in", y: 570, size: 26), StatementInk("£2,150.00", x: 220, y: 570, size: 26, bold: true),
        StatementInk("Money out", x: 620, y: 570, size: 26), StatementInk("£1,204.50", x: 800, y: 570, size: 26, bold: true),
        StatementInk("Mon 23 Nov", y: 690, size: 26, muted: true),
    ] + feedRow("NETFLIX.COM", "-£10.99", y: 750, under: ["DD"])
      + feedRow("TESCO STORES 2041", "-£23.40", y: 870, under: ["VIS"]) + [
        StatementInk("Fri 20 Nov", y: 1010, size: 26, muted: true),
    ] + feedRow("ACME LTD SALARY", "+£2,150.00", y: 1070, under: ["BGC"])
      + feedRow("SKY DIGITAL", "-£46.00", y: 1190, under: ["DD"]))

    /// F4. A subscription tracker's list, screenshotted by someone moving from it: the monthly total large, what is coming
    /// up with when and how often under each, and what was paid this month.
    static let trackerList = StatementShot(inks: [
        StatementInk("Recurring", y: 120, size: 44, bold: true),
        StatementInk("$187.46 / month", y: 200, size: 60, bold: true),
        StatementInk("Upcoming", y: 340, size: 30, bold: true),
    ] + feedRow("Netflix", "$15.49", y: 410, under: ["in 3 days · Monthly"])
      + feedRow("Spotify", "$11.99", y: 530, under: ["in 12 days · Monthly"])
      + feedRow("Car Insurance", "$142.00", y: 650, under: ["Dec 1 · Monthly"])
      + feedRow("Amazon Prime", "$139.00", y: 770, under: ["Mar 14 · Yearly"]) + [
        StatementInk("Paid this month", y: 910, size: 30, bold: true),
    ] + feedRow("Hulu", "$17.99", y: 980, under: ["Paid Nov 14 · Monthly"]))

    /// F5. A payment wallet's home screen: the balance's label alone over it, large; the activity with "Show all" at the
    /// right of its header, the day and the kind under each row; a tab bar.
    static let walletHome = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Balance", y: 150, size: 28, muted: true),
        StatementInk("$25.00", y: 200, size: 64, bold: true),
        StatementInk("Recent activity", y: 360, size: 32, bold: true), StatementInk("Show all", y: 364, size: 28, right: true),
    ] + feedRow("Netflix", "-$15.49", y: 440, under: ["Nov 19 · Automatic Payment"])
      + feedRow("Jane Doe", "+$40.00", y: 560, under: ["Nov 18 · Money received"])
      + feedRow("Etsy", "-$27.30", y: 680, under: ["Nov 16 · Payment"])
      + feedRow("Spotify USA", "-$11.99", y: 800, under: ["Nov 12 · Automatic Payment"]) + [
        StatementInk("Home", x: 120, y: 2110, size: 22, muted: true), StatementInk("Payments", x: 480, y: 2110, size: 22, muted: true),
        StatementInk("Wallet", x: 880, y: 2110, size: 22, muted: true),
    ])

    /// F6. A US bank's activity in columns with the running balance: the title and what is available, the screen's tabs
    /// and search, the column header, the rows still processing and those posted.
    static let usBankActivityColumns: StatementShot = {
        var inks = [StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
                    StatementInk("Checking ...4821", y: 140, size: 40, bold: true)]
        inks += figure("Available balance", "$3,912.40", y: 220, size: 30)
        inks += [StatementInk("Activity", x: 56, y: 310, size: 28, bold: true), StatementInk("Statements", x: 330, y: 310, size: 28),
                 StatementInk("Details", x: 640, y: 310, size: 28),
                 StatementInk("Search activity", y: 390, size: 26, muted: true),
                 StatementInk("Date", x: 56, y: 470, size: 22, bold: true), StatementInk("Description", x: 250, y: 470, size: 22, bold: true),
                 StatementInk("Amount", x: 280, y: 470, size: 22, right: true, bold: true),
                 StatementInk("Balance", x: 56, y: 470, size: 22, right: true, bold: true),
                 StatementInk("Processing", y: 530, size: 24, bold: true)]
        func activity(_ day: String, _ words: String, _ amount: String, _ balance: String?, y: CGFloat) -> [StatementInk] {
            [StatementInk(day, x: 56, y: y, size: 24), StatementInk(words, x: 250, y: y, size: 24),
             StatementInk(amount, x: 280, y: y, size: 24, right: true)]
                + (balance.map { [StatementInk($0, x: 56, y: y, size: 24, right: true)] } ?? [])
        }
        inks += activity("11/22/2026", "NETFLIX.COM", "-$15.49", nil, y: 580)
        inks += [StatementInk("Posted", y: 650, size: 24, bold: true)]
        inks += activity("11/20/2026", "Online Banking transfer to SAV 9912", "-$200.00", "$3,927.89", y: 700)
        inks += activity("11/19/2026", "PLANET FITNESS CLUB FEE", "-$10.00", "$4,127.89", y: 756)
        inks += activity("11/18/2026", "ACME INC DES:PAYROLL", "+$1,850.00", "$4,137.89", y: 812)
        inks += activity("11/14/2026", "HULU 877-8244858 CA", "-$17.99", "$2,287.89", y: 868)
        return StatementShot(inks: inks)
    }()
}
