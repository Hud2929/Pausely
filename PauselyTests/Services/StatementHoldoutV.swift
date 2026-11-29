import CoreGraphics
@testable import Pausely

/// The seventh held-out batch (2026-11-28, V1 to V6): new screens of kinds the parser has met, with new merchants,
/// numbers and furniture. The coordinator's texts character for character, each run where the app puts it. `now` is
/// Monday 23 Nov 2026.
extension StatementHoldout {

    /// A row: the name and its amount on one line, the lines under the name.
    private static func vRow(_ name: String, _ amount: String, y: CGFloat, under: [String] = []) -> [StatementInk] {
        [StatementInk(name, y: y, size: 32, bold: true), StatementInk(amount, y: y, size: 32, right: true)]
            + under.enumerated().map { StatementInk($1, y: y + 46 + CGFloat($0) * 38, size: 26, muted: true) }
    }

    /// A day over its rows, muted, with the day's total at the right when the app shows one.
    private static func vDay(_ day: String, y: CGFloat, total: String? = nil) -> [StatementInk] {
        [StatementInk(day, y: y, size: 26, muted: true)] + (total.map { [StatementInk($0, y: y, size: 26, right: true, muted: true)] } ?? [])
    }

    /// A label on the left and its figure at the right of the same line.
    private static func vFigure(_ label: String, _ value: String, y: CGFloat) -> [StatementInk] {
        [StatementInk(label, y: y, size: 28), StatementInk(value, y: y, size: 28, right: true)]
    }

    /// A tab bar along the bottom: one run a tab.
    private static func vTabs(_ names: [String]) -> [StatementInk] {
        names.enumerated().map { StatementInk($1, x: 60 + CGFloat($0) * 1050 / CGFloat(names.count), y: 2110, size: 22, muted: true) }
    }

    /// V1. A US bank app scrolled down its list: the first day's header is off the screen, so the top rows have none.
    static let usBankScrolled = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Everyday Checking", y: 120, size: 40, bold: true),
    ] + vRow("CRUNCHYROLL *MEMBERSHIP", "-$7.99", y: 220) + vRow("SQ *BLUE BOTTLE COFFEE", "-$6.25", y: 300)
      + vDay("Nov 20, 2026", y: 420)
      + vRow("YOUTUBE TV", "-$72.99", y: 480) + vRow("VENMO PAYMENT 1029384756", "-$45.00", y: 560)
      + vDay("Nov 19, 2026", y: 680)
      + vRow("ACME INC PAYROLL", "+$1,850.00", y: 740) + vRow("PARAMOUNT+", "-$11.99", y: 820)
      + vTabs(["Accounts", "Transfer", "Deposit", "More"]))

    /// V2. A UK app bank's feed: the balance large, the account and its sort code, a day's total beside each day.
    static let ukFeedWithDayTotals = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("£862.40", x: 420, y: 160, size: 64, bold: true),
        StatementInk("Main account · 04-00-75", x: 380, y: 250, size: 26, muted: true),
    ] + vDay("Yesterday", y: 360, total: "-£31.48")
      + vRow("Disney Plus", "-£4.99", y: 420) + vRow("Sainsbury's", "-£18.50", y: 500)
      + vRow("Holiday Pot", "-£7.99", y: 580, under: ["Transfer to pot"])
      + vDay("Saturday 21 November", y: 720, total: "-£15.99")
      + vRow("Apple", "-£15.99", y: 780, under: ["Apple Music · Subscription"])
      + vDay("Friday 20 November", y: 920, total: "+£2,134.01")
      + vRow("ACME LTD", "+£2,150.00", y: 980, under: ["Salary"])
      + vRow("Spotify", "-£11.99", y: 1100) + vRow("Greggs", "-£4.00", y: 1180)
      + vTabs(["Home", "Trends", "Payments", "Help"]))

    /// V3. An Australian bank app: what is available and the balance, the pending rows, then a day over each group.
    static let australianSmartAccess = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Smart Access", y: 120, size: 40, bold: true),
    ] + vFigure("Available", "$1,204.18", y: 210) + vFigure("Balance", "$1,239.17", y: 270) + [
        StatementInk("Pending", y: 380, size: 26, muted: true),
    ] + vRow("BINGE SYDNEY AU", "-$10.00", y: 440) + vRow("UBER *EATS HELP.UBER.COM", "-$24.99", y: 520)
      + vDay("Sun 22 Nov", y: 640)
      + vRow("DISNEY PLUS Sydney AU", "-$13.99", y: 700) + vRow("Kayo Sports Sydney NSW", "-$25.00", y: 780)
      + vRow("Transfer to NetBank Saver", "-$200.00", y: 860)
      + vDay("Sat 21 Nov", y: 980)
      + vRow("Coles 0847 Marrickville NS", "-$63.20", y: 1040) + vRow("Salary ACME PTY LTD", "+$3,200.00", y: 1120))

    /// V4. A Canadian card: the balance, the credit left, the minimum and its day, then the transactions with a filter link.
    static let canadianCashBackCard = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Cash Back Card", y: 120, size: 40, bold: true),
    ] + vFigure("Current balance", "$612.07", y: 210) + vFigure("Available credit", "$4,387.93", y: 270)
      + vFigure("Minimum payment", "$10.00", y: 330) + vFigure("Due date", "Dec 12", y: 390) + [
        StatementInk("Transactions", y: 500, size: 34, bold: true), StatementInk("Filter", y: 504, size: 28, right: true),
    ] + vDay("Nov 22", y: 590)
      + vRow("CRAVE", "$22.00", y: 650) + vRow("TIM HORTONS #4417", "$3.89", y: 730)
      + vDay("Nov 20", y: 850)
      + vRow("AMZN Mktp CA*RT4X81AB2", "$41.13", y: 910) + vRow("PAYMENT - THANK YOU", "-$400.00", y: 990)
      + vDay("Nov 17", y: 1110)
      + vRow("SPOTIFY P2D4F6A8B0", "$11.99", y: 1170))

    /// V5. A French app bank: the balance large with its day under it, the operations under a day each, the kind of
    /// payment under each row.
    static let frenchCompteCourant = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Compte courant", y: 120, size: 40, bold: true),
        StatementInk("1 204,33 €", y: 200, size: 64, bold: true),
        StatementInk("Solde au 23 novembre", y: 290, size: 26, muted: true),
        StatementInk("Opérations", y: 400, size: 34, bold: true),
    ] + vDay("Aujourd'hui", y: 480)
      + vRow("DEEZER", "-11,99 €", y: 540, under: ["Prélèvement"])
      + vRow("MONOPRIX PARIS 15", "-23,80 €", y: 660, under: ["Paiement par carte"])
      + vDay("Hier", y: 800)
      + vRow("SNCF CONNECT", "-45,00 €", y: 860, under: ["Paiement par carte"])
      + vRow("SALAIRE ACME SAS", "+2 450,00 €", y: 980, under: ["Virement reçu"])
      + vDay("vendredi 20 novembre", y: 1120)
      + vRow("ORANGE SA", "-29,99 €", y: 1180, under: ["Prélèvement"]))

    /// V6. A German app bank: the balance large, a day over each group, the kind of payment under each row.
    static let germanHauptkonto = StatementShot(inks: [
        StatementInk("9:41", x: 90, y: 40, size: 30, bold: true),
        StatementInk("Hauptkonto", y: 120, size: 40, bold: true),
        StatementInk("1.482,16 €", y: 200, size: 64, bold: true),
    ] + vDay("Heute", y: 340)
      + vRow("Spotify", "-10,99 €", y: 400, under: ["Lastschrift"])
      + vRow("dm-drogerie markt", "-18,45 €", y: 520, under: ["Kartenzahlung"])
      + vDay("Gestern", y: 660)
      + vRow("Urban Sports Club", "-59,00 €", y: 720, under: ["Lastschrift"])
      + vRow("Max Mustermann", "+50,00 €", y: 840, under: ["Überweisung"])
      + vDay("Freitag, 20. November", y: 980)
      + vRow("Netflix", "-13,99 €", y: 1040, under: ["Lastschrift"])
      + vRow("ACME GmbH", "+2.850,00 €", y: 1160, under: ["Gehalt"]))
}
