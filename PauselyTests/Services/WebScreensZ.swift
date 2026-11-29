import Foundation

/// The fourth graphical batch (Z1 to Z6), made as batches W, X and Y are, each with a look of its own: long descriptors
/// that wrap in the row, the card's own currency under a charge, unsigned charges, a bank's subscriptions tab, pesos, and a
/// weekday with a short date as day headers. The texts are the coordinator's, character for character.
extension WebScreens {

    private static func line(_ path: String, _ color: String, width: String = "1.8") -> String {
        ##"<svg viewBox="0 0 24 24" fill="none" stroke="\##(color)" stroke-width="\##(width)" stroke-linecap="round" stroke-linejoin="round">\##(path)</svg>"##
    }

    private enum Mark {
        static let card = ##"<rect x="2.5" y="5" width="19" height="14" rx="2.5"/><path d="M2.5 10 H21.5"/>"##
        static let cart = ##"<path d="M3 4 H5.5 L8 15 H18 L20.5 7.5 H6.5"/><circle cx="9" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>"##
        static let bank = ##"<path d="M3 9.5 L12 4 L21 9.5 Z M5 10 V18 M9.5 10 V18 M14.5 10 V18 M19 10 V18 M3 20.5 H21"/>"##
        static let music = ##"<path d="M9 18 V6 L20 4 V16"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/>"##
        static let bike = ##"<circle cx="6" cy="16" r="3.5"/><circle cx="18" cy="16" r="3.5"/><path d="M6 16 L10 8 H15 L18 16 M10 8 L13 16 H6"/>"##
        static let search = ##"<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5 L20 20"/>"##
        static let up = ##"<path d="M12 20 V5 M6 11 L12 5 L18 11"/>"##
        static let cup = ##"<path d="M5 9 H17 V14 A5 5 0 0 1 12 19 H10 A5 5 0 0 1 5 14 Z"/><path d="M17 10.5 H18.5 A2.2 2.2 0 0 1 18.5 15 H17"/>"##
        static let down = ##"<path d="M12 4 V19 M6 13 L12 19 L18 13"/>"##
        static let phone = ##"<rect x="7" y="2.5" width="10" height="19" rx="2"/><path d="M11 18.5 H13"/>"##
        static let fuel = ##"<path d="M5 20 V5 A1.5 1.5 0 0 1 6.5 3.5 H12.5 A1.5 1.5 0 0 1 14 5 V20 M3.5 20 H15.5 M5 10 H14"/><path d="M14 8 L17.5 10.5 V17 A1.5 1.5 0 0 0 20.5 17 V9 L18 6.5"/>"##
        static let person = ##"<circle cx="12" cy="8" r="4"/><path d="M4 21 C4.8 16.5 8 14.5 12 14.5 C16 14.5 19.2 16.5 20 21"/>"##
        static let briefcase = ##"<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M9 7 V5 A1 1 0 0 1 10 4 H14 A1 1 0 0 1 15 5 V7 M3 12.5 H21"/>"##
        static let basket = ##"<path d="M3 9 H21 L19 19 H5 Z"/><path d="M8 9 L11 4 M16 9 L13 4"/>"##
        static let chart = ##"<path d="M4 20 V12 M10 20 V6 M16 20 V10 M22 20 H2"/>"##
        static let coin = ##"<circle cx="12" cy="12" r="8.5"/><path d="M9.5 9 H13 A2 2 0 0 1 13 13 H9.5 M9.5 13 H13.5 A2 2 0 0 1 13.5 17 H9.5 M9.5 7.5 V18.5"/>"##
        static let star = ##"<path d="M12 3 L14.7 8.6 L20.8 9.4 L16.4 13.6 L17.5 19.7 L12 16.8 L6.5 19.7 L7.6 13.6 L3.2 9.4 L9.3 8.6 Z"/>"##
        static let grid = ##"<rect x="3.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="13.5" width="7" height="7" rx="1.5"/>"##
        static let repeatArrows = ##"<path d="M4 11 A8 8 0 0 1 18.5 7 M20 4 V8 H16 M20 13 A8 8 0 0 1 5.5 17 M4 20 V16 H8"/>"##
    }

    // MARK: - Z1 A US bank's app, light with a red accent: long descriptors that wrap in the row

    static let z1: String = {
        let red = "#c8102e"
        let css = """
        .title { font-size: 17px; font-weight: 600; text-align: center; padding-top: 6px; }
        .balance { font-size: 40px; font-weight: 700; text-align: center; margin-top: 18px; color: #111; }
        .grey { font-size: 13.5px; color: #6e6e73; text-align: center; margin-top: 2px; }
        .tabsTop { display: flex; justify-content: center; gap: 46px; margin-top: 20px; border-bottom: 1px solid #e5e5ea; }
        .tabsTop span { font-size: 15px; color: #6e6e73; padding-bottom: 9px; }
        .tabsTop .on { color: \(red); font-weight: 600; border-bottom: 3px solid \(red); }
        .head { font-size: 13px; font-weight: 700; color: #6e6e73; background: #f5f5f7; padding: 8px 16px; letter-spacing: 0.3px; }
        .row { display: flex; align-items: center; padding: 10px 16px; border-bottom: 1px solid #ececf0; }
        .icon { width: 34px; height: 34px; border-radius: 7px; background: #fbe9ec; display: flex; align-items: center; justify-content: center; flex: none; }
        .icon svg { width: 18px; height: 18px; }
        .mid { width: 210px; margin-left: 12px; }
        .name { font-size: 13.5px; font-weight: 600; color: #1d1d1f; line-height: 17px; }
        .meta { font-size: 12px; color: #86868b; margin-top: 3px; }
        .amt { margin-left: auto; font-size: 15px; font-weight: 600; color: #1d1d1f; }
        .in { color: #1e8e3e; }
        """
        func row(_ icon: String, _ first: String, _ second: String, _ day: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="icon">\##(line(icon, red))</div><div class="mid"><div class="name">\##(first)<br>\##(second)</div><div class="meta">\##(day)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let body = statusBar("#1d1d1f") + """
        <div class="title">Total Checking (...4821)</div>
        <div class="balance">$3,912.40</div><div class="grey">Available balance</div>
        <div class="tabsTop"><span class="on">Transactions</span><span>Details</span></div>
        <div class="head">Pending</div>
        \(row(Mark.card, "NETFLIX.COM 866-579-7172", "LOS GATOS CA", "Nov 22", "-$15.49"))
        <div class="head">Posted</div>
        \(row(Mark.cart, "CHECKCARD 1120 TRADER", "JOE S #552 AUSTIN TX", "Nov 21", "-$48.17"))
        \(row(Mark.bank, "ACME INC DES:PAYROLL", "ID:9912 INDN:ALEX MORGAN", "Nov 20", "+$1,850.00", into: true))
        \(row(Mark.music, "SPOTIFY USA 877-7781161", "NY", "Nov 19", "-$11.99"))
        \(row(Mark.bike, "PLANET FITNESS CLUB FEE", "512-555-0142 TX", "Nov 18", "-$10.00"))
        """ + tabBar([("Accounts", Icon.bank), ("Pay & transfer", Icon.arrows), ("Plan & track", Mark.chart), ("More", Icon.dots)],
                     accent: red, muted: "#86868b")
        return page(background: "#ffffff", ink: "#1d1d1f", line: "#e5e5ea", css: css, body: body)
    }()

    // MARK: - Z2 A UK money app, dark with a purple accent: the card's own currency under the charge

    static let z2: String = {
        let purple = "#8b5cf6"
        let css = """
        .top { display: flex; justify-content: space-between; align-items: center; padding: 10px 18px 0; }
        .top span { font-size: 28px; font-weight: 800; }
        .top svg { width: 24px; height: 24px; }
        .month { font-size: 14px; font-weight: 600; color: #9b9bb0; padding: 22px 18px 6px; }
        .card { margin: 0 12px; background: #1a1a26; border-radius: 18px; padding: 4px 0; }
        .row { display: flex; align-items: center; padding: 12px 14px; }
        .logo { width: 42px; height: 42px; border-radius: 21px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 17px; font-weight: 700; flex: none; }
        .logo svg { width: 21px; height: 21px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16px; font-weight: 600; }
        .meta { font-size: 12.5px; color: #8e8ea4; margin-top: 3px; }
        .money { text-align: right; }
        .amt { font-size: 16px; font-weight: 600; }
        .fx { font-size: 11.5px; color: #8e8ea4; margin-top: 3px; }
        .in { color: #34d399; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, fx: String? = nil, into: Bool = false) -> String {
            let under = fx.map { ##"<div class="fx">\##($0)</div>"## } ?? ""
            return ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="money"><div class="amt\##(into ? " in" : "")">\##(amount)</div>\##(under)</div></div>"##
        }
        let body = statusBar("#ffffff") + """
        <div class="top"><span>Transactions</span>\(line(Mark.search, "#ffffff", width: "2"))</div>
        <div class="month">November</div>
        <div class="card">
        \(row("S", "#1db954", "Spotify", "20 Nov, 09:14", "-£11.99"))
        \(row("O", "#10a37f", "OpenAI", "19 Nov, 18:02", "-£15.72", fx: "-$20.00"))
        \(row("A", "#232f3e", "Amazon", "18 Nov, 12:30", "-£32.10"))
        \(row("D", "#58cc02", "Duolingo", "17 Nov, 07:45", "-£6.99", fx: "-€7.99"))
        \(row(line(Mark.up, "#ffffff", width: "2"), purple, "Top-up from •• 4821", "15 Nov, 08:00", "+£200.00", into: true))
        </div>
        """ + tabBar([("Home", Icon.home), ("Invest", Mark.chart), ("Payments", Icon.arrows), ("Crypto", Mark.coin), ("Lifestyle", Mark.star)],
                     accent: purple, muted: "#7d7d92")
        return page(background: "#0e0e15", ink: "#f4f4fa", line: "#24243a", css: css, body: body)
    }()

    // MARK: - Z3 A Canadian bank's app, light with a green accent: charges unsigned

    static let z3: String = {
        let green = "#00843d"
        let css = """
        .title { font-size: 24px; font-weight: 700; padding: 8px 18px 0; }
        .tiles { display: flex; gap: 10px; padding: 16px 18px 0; }
        .tile { flex: 1; background: #f1f7f3; border-radius: 12px; padding: 11px 13px; }
        .tile .label { font-size: 12.5px; color: #6b7a70; }
        .tile .figure { font-size: 20px; font-weight: 700; margin-top: 3px; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 24px 18px 2px; }
        .head span { font-size: 18px; font-weight: 700; }
        .head a { font-size: 14px; color: \(green); font-weight: 600; }
        .day { font-size: 12.5px; font-weight: 600; color: #6b7a70; padding: 14px 18px 4px; }
        .row { display: flex; align-items: center; padding: 10px 18px; border-bottom: 1px solid #edf1ee; }
        .logo { width: 38px; height: 38px; border-radius: 19px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 16px; font-weight: 700; flex: none; }
        .logo svg { width: 20px; height: 20px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 14.5px; font-weight: 600; }
        .meta { font-size: 12.5px; color: #7b8a80; margin-top: 2px; }
        .amt { font-size: 15px; font-weight: 600; }
        .in { color: \(green); }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar("#17201a") + """
        <div class="title">Chequing</div>
        <div class="tiles"><div class="tile"><div class="label">Balance</div><div class="figure">$2,481.07</div></div>
        <div class="tile"><div class="label">Available</div><div class="figure">$2,481.07</div></div></div>
        <div class="head"><span>Transactions</span><a>Filter</a></div>
        <div class="day">Nov 22, 2026</div>
        \(row("N", "#e50914", "NETFLIX.COM", "Visa Debit purchase", "$16.49"))
        \(row(line(Mark.cup, white), "#c8102e", "TIM HORTONS #4417", "Point of sale", "$3.89"))
        <div class="day">Nov 20, 2026</div>
        \(row(line(Mark.down, white, width: "2"), green, "PAYROLL DEPOSIT ACME", "Direct deposit", "+$1,850.00", into: true))
        \(row(line(Mark.phone, white), "#0066a4", "BELL MOBILITY", "Pre-authorized debit", "$72.32"))
        <div class="day">Nov 18, 2026</div>
        \(row("G", "#e2231a", "GOODLIFE FITNESS", "Pre-authorized debit", "$34.99"))
        """ + tabBar([("Home", Icon.home), ("Move money", Icon.arrows), ("Invest", Mark.chart), ("More", Icon.dots)],
                     accent: green, muted: "#7b8a80")
        return page(background: "#ffffff", ink: "#17201a", line: "#e4ebe6", css: css, body: body)
    }()

    // MARK: - Z4 A bank's subscriptions tab, light: a link in every row

    static let z4: String = {
        let blue = "#0a66d8"
        let css = """
        .title { font-size: 28px; font-weight: 800; padding: 8px 18px 0; }
        .grey { font-size: 14px; color: #74777f; padding: 4px 18px 0; }
        .head { font-size: 13px; font-weight: 700; color: #74777f; padding: 22px 18px 4px; letter-spacing: 0.3px; }
        .row { display: flex; align-items: center; padding: 12px 18px; border-bottom: 1px solid #eceef2; }
        .ended { opacity: 0.5; }
        .logo { width: 42px; height: 42px; border-radius: 21px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 16px; font-weight: 700; flex: none; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16px; font-weight: 600; color: #15171c; }
        .meta { font-size: 13px; color: #74777f; margin-top: 2px; }
        .link { font-size: 13px; color: \(blue); font-weight: 600; margin-top: 4px; }
        .money { text-align: right; }
        .amt { font-size: 16px; font-weight: 700; color: #15171c; }
        .per { font-size: 12px; color: #74777f; margin-top: 2px; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, link: Bool = true, per: Bool = true,
                 ended: Bool = false) -> String {
            let manage = link ? ##"<div class="link">Manage</div>"## : ""
            let monthly = per ? ##"<div class="per">Monthly</div>"## : ""
            return ##"<div class="row\##(ended ? " ended" : "")"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div>\##(manage)</div><div class="money"><div class="amt">\##(amount)</div>\##(monthly)</div></div>"##
        }
        let body = statusBar("#15171c") + """
        <div class="title">Subscriptions</div>
        <div class="grey">3 active · £37.97 a month</div>
        <div style="height: 10px"></div>
        \(row("N", "#e50914", "Netflix", "Next payment 26 Nov", "£10.99"))
        \(row("S", "#1db954", "Spotify", "Next payment 5 Dec", "£11.99"))
        \(row("X", "#107c10", "Xbox Game Pass", "Next payment 12 Dec", "£14.99"))
        <div class="head">Ended</div>
        \(row("D+", "#0e2a8c", "Disney Plus", "Ended 3 Nov", "£7.99", link: false, per: false, ended: true))
        """ + tabBar([("Home", Icon.home), ("Payments", Icon.arrows), ("Subscriptions", Mark.repeatArrows), ("Help", Icon.help)],
                     accent: blue, muted: "#8a8d95")
        return page(background: "#ffffff", ink: "#15171c", line: "#e6e8ec", css: css, body: body)
    }()

    // MARK: - Z5 A Mexican bank's app, dark blue: pesos

    static let z5: String = {
        let cyan = "#39c6f4"
        let css = """
        .title { font-size: 17px; font-weight: 600; text-align: center; padding-top: 6px; }
        .balance { font-size: 38px; font-weight: 700; text-align: center; margin-top: 18px; }
        .grey { font-size: 14px; color: #8ea3c7; text-align: center; margin-top: 2px; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 28px 18px 4px; }
        .head span { font-size: 19px; font-weight: 700; }
        .head a { font-size: 14px; color: \(cyan); font-weight: 600; }
        .day { font-size: 13px; font-weight: 700; color: #8ea3c7; padding: 14px 18px 4px; }
        .row { display: flex; align-items: center; padding: 10px 18px; border-bottom: 1px solid #13284f; }
        .logo { width: 40px; height: 40px; border-radius: 20px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 16px; font-weight: 700; flex: none; }
        .logo svg { width: 20px; height: 20px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 14.5px; font-weight: 600; }
        .meta { font-size: 12.5px; color: #8ea3c7; margin-top: 2px; }
        .amt { font-size: 15.5px; font-weight: 600; }
        .in { color: #4ade80; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar(white) + """
        <div class="title">Cuenta Débito ••4821</div>
        <div class="balance">$12,480.55</div><div class="grey">Saldo disponible</div>
        <div class="head"><span>Movimientos</span><a>Ver más</a></div>
        <div class="day">Hoy</div>
        \(row("N", "#e50914", "NETFLIX MEXICO", "Cargo recurrente", "-$219.00"))
        \(row(line(Mark.fuel, white), "#d71920", "OXXO GAS QUERETARO", "Compra con tarjeta", "-$600.00"))
        <div class="day">Ayer</div>
        \(row("S", "#1db954", "SPOTIFY MEXICO", "Cargo recurrente", "-$129.00"))
        \(row(line(Mark.person, white), "#4b5d80", "SPEI ENVIADO JUAN PEREZ", "Transferencia", "-$1,500.00"))
        <div class="day">20 nov</div>
        \(row(line(Mark.briefcase, white), "#2b6e4f", "NOMINA ACME SA DE CV", "Depósito", "+$18,500.00", into: true))
        \(row(line(Mark.phone, white), "#00377b", "TELCEL", "Cargo recurrente", "-$399.00"))
        """ + tabBar([("Inicio", Icon.home), ("Transferir", Icon.arrows), ("Pagar", Icon.card), ("Más", Mark.grid)],
                     accent: cyan, muted: "#7a8db0")
        return page(background: "#071a3d", ink: "#eef3fc", line: "#13284f", css: css, body: body)
    }()

    // MARK: - Z6 A German savings bank's app, light with a red accent: a weekday and a short date as day headers

    static let z6: String = {
        let red = "#e30613"
        let css = """
        .title { font-size: 26px; font-weight: 700; padding: 8px 18px 0; }
        .iban { font-size: 13px; color: #7c7c80; padding: 3px 18px 0; }
        .balance { font-size: 32px; font-weight: 700; padding: 10px 18px 0; }
        .head { font-size: 19px; font-weight: 700; padding: 24px 18px 2px; }
        .sub { font-size: 13px; font-weight: 700; color: \(red); padding: 14px 18px 4px; }
        .day { font-size: 13px; font-weight: 600; color: #7c7c80; padding: 14px 18px 4px; background: #f7f7f8; }
        .row { display: flex; align-items: center; padding: 10px 18px; border-bottom: 1px solid #ededf0; }
        .logo { width: 38px; height: 38px; border-radius: 19px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-size: 15px; font-weight: 700; flex: none; }
        .logo svg { width: 19px; height: 19px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 15px; font-weight: 500; }
        .meta { font-size: 12.5px; color: #7c7c80; margin-top: 2px; }
        .amt { font-size: 15px; font-weight: 600; color: #1c1c1e; }
        .in { color: #1e8e3e; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar("#1c1c1e") + """
        <div class="title">Girokonto</div>
        <div class="iban">DE12 3456 7890 1234 5678 90</div>
        <div class="balance">2.341,55 €</div>
        <div class="head">Umsätze</div>
        <div class="sub">Vorgemerkt</div>
        \(row("N", "#e50914", "Netflix International B.V.", "Lastschrift", "-13,99 €"))
        <div class="day">Mo., 23.11.</div>
        \(row(line(Mark.basket, white), "#cc071e", "REWE Markt GmbH", "Kartenzahlung", "-42,10 €"))
        <div class="day">Fr., 20.11.</div>
        \(row(line(Mark.phone, white), "#e20074", "Telekom Deutschland GmbH", "Lastschrift", "-39,95 €"))
        \(row(line(Mark.briefcase, white), "#5a5a60", "ACME GmbH", "Lohn/Gehalt", "+2.850,00 €", into: true))
        <div class="day">Mi., 18.11.</div>
        \(row("S", "#1db954", "Spotify AB", "Lastschrift", "-10,99 €"))
        """ + tabBar([("Finanzen", Icon.euro), ("Überweisen", Icon.send), ("Postfach", Icon.inbox), ("Mehr", Icon.dots)],
                     accent: red, muted: "#8a8a8f")
        return page(background: "#ffffff", ink: "#1c1c1e", line: "#e5e5ea", css: css, body: body)
    }()
}
