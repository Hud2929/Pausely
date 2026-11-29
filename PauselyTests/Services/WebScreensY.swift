import Foundation

/// The third graphical batch (Y1 to Y6), made as batches W and X are, each with a look of its own: the day under the
/// amount, day headers in shaded bands, a category pill and points, the day first in a German subline, a French bank's
/// narrow table, and a balance under each settled amount. The texts are the coordinator's, character for character.
extension WebScreens {

    private static func stroke(_ path: String, _ color: String, width: String = "1.8") -> String {
        ##"<svg viewBox="0 0 24 24" fill="none" stroke="\##(color)" stroke-width="\##(width)" stroke-linecap="round" stroke-linejoin="round">\##(path)</svg>"##
    }

    private enum Shape {
        static let cup = ##"<path d="M5 9 H17 V14 A5 5 0 0 1 12 19 H10 A5 5 0 0 1 5 14 Z"/><path d="M17 10.5 H18.5 A2.2 2.2 0 0 1 18.5 15 H17"/>"##
        static let arrowDown = ##"<path d="M12 4 V19 M6 13 L12 19 L18 13"/>"##
        static let search = ##"<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5 L20 20"/>"##
        static let apple = ##"<path d="M12 7.5 C10 6 6 6.5 6 11 C6 15.5 9 20 10.5 20 C11.5 20 11.7 19.4 12 19.4 C12.3 19.4 12.5 20 13.5 20 C15 20 18 15.5 18 11 C18 6.5 14 6 12 7.5 Z"/><path d="M12 7.5 C12 5.5 13 4 15 3.5"/>"##
        static let film = ##"<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M7 5 V19 M17 5 V19 M3 9.5 H7 M3 14.5 H7 M17 9.5 H21 M17 14.5 H21"/>"##
        static let basket = ##"<path d="M3 9 H21 L19 19 H5 Z"/><path d="M8 9 L11 4 M16 9 L13 4"/>"##
        static let bike = ##"<circle cx="6" cy="16" r="3.5"/><circle cx="18" cy="16" r="3.5"/><path d="M6 16 L10 8 H15 L18 16 M10 8 L13 16 H6"/>"##
        static let box = ##"<path d="M3 7.5 L12 3 L21 7.5 V16.5 L12 21 L3 16.5 Z M3 7.5 L12 12 L21 7.5 M12 12 V21"/>"##
        static let back = ##"<path d="M20 12 H5 M11 6 L5 12 L11 18"/>"##
        static let person = ##"<circle cx="12" cy="8" r="4"/><path d="M4 21 C4.8 16.5 8 14.5 12 14.5 C16 14.5 19.2 16.5 20 21"/>"##
        static let arrows = ##"<path d="M4 8 H18 M14 4 L18 8 L14 12"/><path d="M20 16 H6 M10 12 L6 16 L10 20"/>"##
        static let cart = ##"<path d="M3 4 H5.5 L8 15 H18 L20.5 7.5 H6.5"/><circle cx="9" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>"##
        static let lock = ##"<rect x="1" y="6" width="10" height="7.5" rx="1.5" fill="#333"/><path d="M3 6 V4.2 A3 3 0 0 1 9 4.2 V6" fill="none" stroke="#333" stroke-width="1.6"/>"##
        static let gift = ##"<rect x="3" y="9" width="18" height="12" rx="1.5"/><path d="M12 9 V21 M3 13 H21"/>"##
        static let piggy = ##"<path d="M4 12 A7 6 0 0 1 18 10 L20.5 9.5 L20 12.5 A7 6 0 0 1 8 18 V20 H6 V17 A6 6 0 0 1 4 12 Z"/>"##
    }

    // MARK: - Y1 A US bank's app, light with a blue accent: the day under the amount

    static let y1: String = {
        let blue = "#1f6feb"
        let css = """
        .title { font-size: 17px; font-weight: 600; text-align: center; padding-top: 6px; }
        .balance { font-size: 42px; font-weight: 700; text-align: center; margin-top: 20px; letter-spacing: -0.6px; color: #0f1a2b; }
        .grey { font-size: 14px; color: #7a8599; text-align: center; margin-top: 2px; }
        .head { display: flex; justify-content: space-between; align-items: center; padding: 30px 18px 6px; }
        .head span { font-size: 20px; font-weight: 700; }
        .head svg { width: 22px; height: 22px; }
        .row { display: flex; align-items: center; padding: 12px 18px; border-bottom: 1px solid #eef1f6; }
        .logo { width: 40px; height: 40px; border-radius: 20px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 17px; font-weight: 700; flex: none; }
        .logo svg { width: 21px; height: 21px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16px; font-weight: 600; color: #0f1a2b; }
        .meta { font-size: 13px; color: #7a8599; margin-top: 2px; }
        .money { text-align: right; }
        .amt { font-size: 16px; font-weight: 600; color: #0f1a2b; }
        .day { font-size: 12px; color: #98a2b3; margin-top: 3px; }
        .in { color: #128a4b; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, _ day: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="money"><div class="amt\##(into ? " in" : "")">\##(amount)</div><div class="day">\##(day)</div></div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar("#0f1a2b") + """
        <div class="title">Checking ••4821</div>
        <div class="balance">$3,912.40</div><div class="grey">Available balance</div>
        <div class="head"><span>Activity</span>\(stroke(Shape.search, "#0f1a2b", width: "2"))</div>
        \(row("N", "#e50914", "Netflix", "Subscription", "-$15.49", "Nov 22"))
        \(row(stroke(Shape.cup, white), "#6f4e37", "Blue Bottle Coffee", "Debit card purchase", "-$6.25", "Nov 21"))
        \(row("S", "#1db954", "Spotify USA", "Subscription", "-$11.99", "Nov 20"))
        \(row(stroke(Shape.arrowDown, white, width: "2"), blue, "ACME Inc Payroll", "Direct deposit", "+$1,850.00", "Nov 20", into: true))
        \(row("H", "#1ce783", "Hulu", "Subscription", "-$17.99", "Nov 14"))
        """ + tabBar([("Accounts", Icon.bank), ("Pay & transfer", Icon.arrows), ("Deposit", Icon.down), ("More", Icon.dots)],
                     accent: blue, muted: "#8a94a6")
        return page(background: "#ffffff", ink: "#0f1a2b", line: "#e6eaf1", css: css, body: body)
    }()

    // MARK: - Y2 A UK app bank, dark, day headers in shaded bands

    static let y2: String = {
        let css = """
        .balance { font-size: 44px; font-weight: 700; text-align: center; margin-top: 28px; }
        .grey { font-size: 14px; color: #8d94a3; text-align: center; margin-top: 2px; }
        .band { display: flex; justify-content: space-between; background: #1e222b; padding: 9px 18px; margin-top: 18px;
                font-size: 14px; font-weight: 600; color: #b8bfcc; }
        .row { display: flex; align-items: center; padding: 0 18px; height: 66px; border-bottom: 1px solid #1c2029; }
        .logo { width: 40px; height: 40px; border-radius: 11px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 15px; font-weight: 700; flex: none; }
        .logo svg { width: 21px; height: 21px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16.5px; font-weight: 500; }
        .meta { font-size: 13px; color: #8d94a3; margin-top: 2px; }
        .italic { font-style: italic; }
        .amt { font-size: 16.5px; font-weight: 600; }
        .in { color: #4fd18b; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ amount: String, meta: String? = nil, italic: Bool = false, into: Bool = false) -> String {
            let sub = meta.map { ##"<div class="meta\##(italic ? " italic" : "")">\##($0)</div>"## } ?? ""
            return ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div>\##(sub)</div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        func band(_ day: String, _ total: String) -> String { ##"<div class="band"><span>\##(day)</span><span>\##(total)</span></div>"## }
        let body = statusBar("#ffffff") + """
        <div class="balance">£862.40</div><div class="grey">Main account</div>
        \(band("Today", "-£28.48"))
        \(row("D+", "#0e2a8c", "Disney Plus", "-£4.99"))
        \(row("S", "#f06c00", "Sainsbury's", "-£23.49", meta: "Pending", italic: true))
        \(band("Yesterday", "-£15.99"))
        \(row(stroke(Shape.apple, "#ffffff"), "#3a3f4b", "Apple", "-£15.99", meta: "Apple Music"))
        \(band("Friday 20 November", "+£2,134.01"))
        \(row("A", "#5b6472", "ACME LTD", "+£2,150.00", meta: "Salary", into: true))
        \(row("S", "#1db954", "Spotify", "-£11.99"))
        \(row("G", "#00558f", "Greggs", "-£4.00"))
        """ + tabBar([("Home", Icon.home), ("Trends", Icon.chart), ("Payments", Icon.send), ("Help", Icon.help)],
                     accent: "#ff7a59", muted: "#7f8696")
        return page(background: "#12151b", ink: "#f1f3f7", line: "#222733", css: css, body: body)
    }()

    // MARK: - Y3 A card's app, dark: a category pill under each name, points under each amount

    static let y3: String = {
        let violet = "#a78bfa"
        let css = """
        .title { font-size: 18px; font-weight: 700; padding: 8px 18px 0; }
        .figures { display: flex; justify-content: space-between; padding: 18px 18px 0; font-size: 15px; }
        .figures b { font-size: 17px; }
        .head { font-size: 18px; font-weight: 700; padding: 28px 18px 6px; }
        .row { display: flex; align-items: center; padding: 11px 18px; border-bottom: 1px solid #262636; }
        .icon { width: 38px; height: 38px; border-radius: 9px; background: #262640; display: flex; align-items: center; justify-content: center; flex: none; }
        .icon svg { width: 20px; height: 20px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 14px; font-weight: 600; letter-spacing: 0.2px; }
        .meta { display: flex; align-items: center; gap: 8px; margin-top: 4px; font-size: 12px; color: #9a98b5; }
        .pill { border: 1px solid #5b5980; border-radius: 9px; padding: 0 7px; font-size: 11px; color: #c4c2e0; }
        .money { text-align: right; margin-left: 8px; }
        .amt { font-size: 15.5px; font-weight: 600; }
        .pts { font-size: 11.5px; color: #8c8aa8; margin-top: 3px; }
        .in { color: #4fd18b; }
        """
        func row(_ icon: String, _ name: String, _ pill: String, _ day: String, _ amount: String, _ points: String?, into: Bool = false) -> String {
            let pts = points.map { ##"<div class="pts">\##($0)</div>"## } ?? ""
            return ##"<div class="row"><div class="icon">\##(stroke(icon, violet))</div><div class="mid"><div class="name">\##(name)</div><div class="meta"><span class="pill">\##(pill)</span><span>\##(day)</span></div></div><div class="money"><div class="amt\##(into ? " in" : "")">\##(amount)</div>\##(pts)</div></div>"##
        }
        let body = statusBar("#ffffff") + """
        <div class="title">Rewards Card ••1234</div>
        <div class="figures"><span>Balance <b>$842.19</b></span><span>Points <b>12,480</b></span></div>
        <div class="head">Latest transactions</div>
        \(row(Shape.film, "HULU", "Entertainment", "Nov 22", "$17.99", "+18 pts"))
        \(row(Shape.basket, "WHOLEFDS MKT 10234", "Groceries", "Nov 21", "$64.12", "+128 pts"))
        \(row(Shape.bike, "PELOTON MEMBERSHIP", "Health", "Nov 20", "$44.00", "+44 pts"))
        \(row(Shape.box, "AMZN Mktp US*2K4LL8YH3", "Shopping", "Nov 19", "$23.45", "+23 pts"))
        \(row(Shape.back, "PAYMENT - THANK YOU", "Payment", "Nov 15", "-$300.00", nil, into: true))
        """ + tabBar([("Home", Icon.home), ("Rewards", Shape.gift), ("Pay", Icon.card), ("Account", Icon.person)],
                     accent: violet, muted: "#7f7d99")
        return page(background: "#15151f", ink: "#f2f1fa", line: "#262636", css: css, body: body)
    }()

    // MARK: - Y4 A German app bank, dark: the day first in each subline, a real minus

    static let y4: String = {
        let css = """
        .title { font-size: 26px; font-weight: 700; padding: 8px 20px 0; }
        .balance { font-size: 36px; font-weight: 600; padding: 10px 20px 0; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 30px 20px 6px; }
        .head span { font-size: 19px; font-weight: 700; }
        .head a { font-size: 14px; color: #ff6b6b; font-weight: 600; }
        .row { display: flex; align-items: center; padding: 11px 20px; border-bottom: 1px solid #252525; }
        .logo { width: 40px; height: 40px; border-radius: 20px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 16px; font-weight: 700; flex: none; }
        .logo svg { width: 20px; height: 20px; }
        .mid { flex: 1; margin-left: 13px; }
        .name { font-size: 16px; font-weight: 500; }
        .meta { font-size: 12.5px; color: #8e8e93; margin-top: 3px; }
        .amt { font-size: 16px; font-weight: 600; }
        .in { color: #34c759; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar(white) + """
        <div class="title">Hauptkonto</div>
        <div class="balance">1.482,16 €</div>
        <div class="head"><span>Umsätze</span><a>Alle anzeigen</a></div>
        \(row("S", "#1db954", "Spotify", "22.11.2026 · Lastschrift", "−10,99 €"))
        \(row(stroke(Shape.basket, white), "#d6001c", "dm-drogerie markt", "21.11.2026 · Kartenzahlung", "−18,45 €"))
        \(row("U", "#0047ff", "Urban Sports Club", "20.11.2026 · Lastschrift", "−59,00 €"))
        \(row(stroke(Shape.person, white), "#4a4a4f", "Max Mustermann", "19.11.2026 · Überweisung", "+50,00 €", into: true))
        \(row("N", "#e50914", "Netflix", "12.11.2026 · Lastschrift", "−13,99 €"))
        """ + tabBar([("Start", Icon.home), ("Karten", Icon.card), ("Sparen", Shape.piggy), ("Profil", Icon.person)],
                     accent: "#ff6b6b", muted: "#8e8e93")
        return page(background: "#0d0d0f", ink: "#f2f2f7", line: "#252525", css: css, body: body)
    }()

    // MARK: - Y5 A French bank's website on a phone, light: a narrow table whose descriptions wrap

    static let y5: String = {
        let css = """
        .browser { height: 50px; background: #f2f2f4; display: flex; align-items: center; justify-content: center; border-bottom: 0.5px solid #d9d9de; }
        .field { width: 280px; height: 34px; border-radius: 10px; background: #e4e4e9; display: flex; align-items: center; justify-content: center;
                 gap: 6px; font-size: 15px; color: #27282c; }
        .field svg { width: 12px; height: 14px; }
        .site { padding: 0 12px; }
        h1 { font-size: 23px; font-weight: 700; margin: 18px 0 12px; color: #00305e; }
        .select { display: inline-block; border: 1px solid #b9c2cf; border-radius: 6px; padding: 7px 10px; font-size: 13px; color: #333; margin-bottom: 14px; }
        table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
        th { text-align: left; background: #00305e; color: #fff; font-weight: 600; padding: 8px 5px; }
        td { padding: 9px 5px; vertical-align: top; color: #1f1f1f; border-bottom: 1px solid #e3e7ee; }
        .num { text-align: right; white-space: nowrap; width: 64px; }
        .date { white-space: nowrap; width: 44px; }
        .footer { font-size: 13px; color: #444; margin-top: 14px; }
        """
        func row(_ date: String, _ first: String, _ second: String?, debit: String? = nil, credit: String? = nil) -> String {
            let words = second.map { "\(first)<br>\($0)" } ?? first
            return ##"<tr><td class="date">\##(date)</td><td>\##(words)</td><td class="num">\##(debit ?? "")</td><td class="num">\##(credit ?? "")</td></tr>"##
        }
        let body = """
        <div style="height: 54px; background: #f2f2f4">\(statusBar("#111111"))</div>
        <div class="browser"><div class="field"><svg viewBox="0 0 12 14">\(Shape.lock)</svg>banque.example</div></div>
        <div class="site">
        <h1>Mes opérations</h1>
        <div class="select">30 derniers jours ▾</div>
        <table><tr><th>Date</th><th>Libellé</th><th class="num">Débit</th><th class="num">Crédit</th></tr>
        \(row("22/11", "PRLV SEPA NETFLIX", "INTERNATIONAL B.V.", debit: "13,49"))
        \(row("21/11", "CARTE 20/11 MONOPRIX", "PARIS 15", debit: "23,80"))
        \(row("20/11", "VIR SEPA ACME SAS", "SALAIRE NOVEMBRE", credit: "2 450,00"))
        \(row("18/11", "PRLV SEPA DEEZER", "PREMIUM", debit: "11,99"))
        \(row("14/11", "PRLV SEPA ORANGE SA", nil, debit: "29,99"))
        </table>
        <div class="footer">Solde au 22/11 : 1 204,33 €</div>
        </div>
        """
        return page(background: "#ffffff", ink: "#1f1f1f", line: "#d9d9de", css: css, body: body)
    }()

    // MARK: - Y6 An Australian bank's app, light with a yellow accent: a balance under each settled amount

    static let y6: String = {
        let yellow = "#f2b705"
        let css = """
        .title { font-size: 24px; font-weight: 800; padding: 8px 20px 0; color: #1c1c1c; }
        .figures { display: flex; gap: 40px; padding: 16px 20px 0; }
        .figures .label { font-size: 13px; color: #7d7d7d; }
        .figures .figure { font-size: 22px; font-weight: 700; margin-top: 2px; }
        .head { font-size: 15px; font-weight: 700; padding: 26px 20px 6px; color: #5c5c5c; }
        .day { font-size: 13px; font-weight: 700; color: #7d7d7d; padding: 16px 20px 6px; border-top: 6px solid #f6f6f6; }
        .row { display: flex; align-items: center; padding: 10px 20px; }
        .logo { width: 38px; height: 38px; border-radius: 19px; display: flex; align-items: center; justify-content: center;
                font-size: 15px; font-weight: 800; flex: none; color: #1c1c1c; background: \(yellow); }
        .logo svg { width: 20px; height: 20px; }
        .name { flex: 1; margin-left: 12px; font-size: 14.5px; font-weight: 600; color: #1c1c1c; }
        .money { text-align: right; margin-left: 8px; }
        .amt { font-size: 15px; font-weight: 700; color: #1c1c1c; }
        .bal { font-size: 11.5px; color: #9a9a9a; margin-top: 2px; }
        .in { color: #128a4b; }
        """
        func row(_ logo: String, _ name: String, _ amount: String, _ balance: String?, into: Bool = false) -> String {
            let bal = balance.map { ##"<div class="bal">\##($0)</div>"## } ?? ""
            return ##"<div class="row"><div class="logo">\##(logo)</div><div class="name">\##(name)</div><div class="money"><div class="amt\##(into ? " in" : "")">\##(amount)</div>\##(bal)</div></div>"##
        }
        let ink = "#1c1c1c"
        let body = statusBar(ink) + """
        <div class="title">Smart Access</div>
        <div class="figures"><div><div class="label">Available</div><div class="figure">$1,204.18</div></div>
        <div><div class="label">Balance</div><div class="figure">$1,239.17</div></div></div>
        <div class="head">Pending</div>
        \(row("B", "BINGE SYDNEY AU", "-$10.00", nil))
        <div class="day">Sun 22 Nov</div>
        \(row("D+", "DISNEY PLUS Sydney AU", "-$13.99", "$1,204.18"))
        \(row(stroke(Shape.arrows, ink), "Transfer to NetBank Saver", "-$200.00", "$1,218.17"))
        <div class="day">Sat 21 Nov</div>
        \(row(stroke(Shape.cart, ink), "Coles 0847 Marrickville NS", "-$63.20", "$1,418.17"))
        \(row(stroke(Shape.arrowDown, ink, width: "2"), "Salary ACME PTY LTD", "+$3,200.00", "$1,481.37", into: true))
        """ + tabBar([("Home", Icon.home), ("Accounts", Icon.bank), ("Pay", Icon.send), ("Cards", Icon.card)],
                     accent: "#c79400", muted: "#8a8a8a")
        return page(background: "#ffffff", ink: ink, line: "#ececec", css: css, body: body)
    }()
}
