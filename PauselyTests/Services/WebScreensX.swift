import Foundation

/// The second graphical batch (X1 to X6), made as `WebScreens` makes batch W, each with a look of its own: a credit union
/// in green, a high-street bank in navy, a card's tiles, a Spanish bank in blue, a Japanese card and an Arabic bank read
/// right to left. The texts are the coordinator's, character for character.
extension WebScreens {

    /// A glyph in a 24-point box, stroked in one colour.
    private static func glyph(_ path: String, _ color: String, width: String = "1.8") -> String {
        ##"<svg viewBox="0 0 24 24" fill="none" stroke="\##(color)" stroke-width="\##(width)" stroke-linecap="round" stroke-linejoin="round">\##(path)</svg>"##
    }

    private enum Glyph {
        static let play = ##"<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M10 9 L15 12 L10 15 Z"/>"##
        static let fork = ##"<path d="M7 3 V10 M5 3 V8 A2 2 0 0 0 9 8 V3 M7 10 V21 M16 3 C13.5 5 13.5 11 16 12 V21"/>"##
        static let bank = ##"<path d="M3 9.5 L12 4 L21 9.5 Z M5 10 V18 M9.5 10 V18 M14.5 10 V18 M19 10 V18 M3 20.5 H21"/>"##
        static let bike = ##"<circle cx="6" cy="16" r="3.5"/><circle cx="18" cy="16" r="3.5"/><path d="M6 16 L10 8 H15 L18 16 M10 8 L13 16 H6 M14 5 H16.5"/>"##
        static let send = ##"<path d="M21 3 L3 10.5 L10.5 13.5 L13.5 21 Z"/><path d="M10.5 13.5 L21 3"/>"##
        static let basket = ##"<path d="M3 9 H21 L19 19 H5 Z"/><path d="M8 9 L11 4 M16 9 L13 4 M9 13 V16 M15 13 V16"/>"##
        static let arrowDown = ##"<path d="M12 4 V19 M6 13 L12 19 L18 13"/>"##
        static let film = ##"<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M7 5 V19 M17 5 V19 M3 9.5 H7 M3 14.5 H7 M17 9.5 H21 M17 14.5 H21"/>"##
        static let bag = ##"<path d="M5 8 H19 L18 21 H6 Z"/><path d="M9 8 V6 A3 3 0 0 1 15 6 V8"/>"##
        static let news = ##"<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 8 H17 M7 12 H17 M7 16 H13"/>"##
        static let car = ##"<path d="M4 16 V12 L6.5 7 H17.5 L20 12 V16 Z M4 12 H20"/><circle cx="8" cy="16.5" r="1.6"/><circle cx="16" cy="16.5" r="1.6"/>"##
        static let back = ##"<path d="M20 12 H5 M11 6 L5 12 L11 18"/>"##
        static let person = ##"<circle cx="12" cy="8" r="4"/><path d="M4 21 C4.8 16.5 8 14.5 12 14.5 C16 14.5 19.2 16.5 20 21"/>"##
        static let briefcase = ##"<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M9 7 V5 A1 1 0 0 1 10 4 H14 A1 1 0 0 1 15 5 V7 M3 12.5 H21"/>"##
        static let phone = ##"<rect x="7" y="2.5" width="10" height="19" rx="2"/><path d="M11 18.5 H13"/>"##
        static let cup = ##"<path d="M5 9 H17 V14 A5 5 0 0 1 12 19 H10 A5 5 0 0 1 5 14 Z"/><path d="M17 10.5 H18.5 A2.2 2.2 0 0 1 18.5 15 H17"/><path d="M8 3.5 C7 5 9 5.5 8 7 M12 3.5 C11 5 13 5.5 12 7"/>"##
        static let cart = ##"<path d="M3 4 H5.5 L8 15 H18 L20.5 7.5 H6.5"/><circle cx="9" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>"##
        static let filter = ##"<path d="M3 5 H21 L14 13 V19 L10 21 V13 Z"/>"##
        static let menu = ##"<path d="M4 6 H20 M4 12 H20 M4 18 H20"/>"##
        static let grid = ##"<rect x="3.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="13.5" width="7" height="7" rx="1.5"/>"##
        static let star = ##"<path d="M12 3 L14.7 8.6 L20.8 9.4 L16.4 13.6 L17.5 19.7 L12 16.8 L6.5 19.7 L7.6 13.6 L3.2 9.4 L9.3 8.6 Z"/>"##
        static let tag = ##"<path d="M3 12 V4 H11 L21 14 L14 21 Z"/><circle cx="7.5" cy="8" r="1.4"/>"##
    }

    // MARK: - X1 A US credit union's app, light with a green accent

    static let x1: String = {
        let green = "#1a8a4a"
        let css = """
        .hello { font-size: 26px; font-weight: 700; padding: 10px 20px 0; letter-spacing: -0.3px; }
        .cards { display: flex; gap: 12px; padding: 16px 0 0 20px; width: 640px; }
        .acct { width: 226px; flex: none; border-radius: 18px; padding: 14px 16px; background: #eef7f1; border: 1px solid #d5eadc; }
        .acct .label { font-size: 13px; font-weight: 600; color: #2d4a38; }
        .acct .figure { font-size: 24px; font-weight: 700; margin-top: 8px; color: #10251a; }
        .acct .grey { font-size: 12px; color: #7b8a81; margin-top: 2px; }
        .head { display: flex; justify-content: space-between; align-items: center; padding: 22px 20px 6px; }
        .head span { font-size: 20px; font-weight: 700; }
        .head svg { width: 22px; height: 22px; }
        .row { display: flex; align-items: center; padding: 10px 20px; border-bottom: 1px solid #edf0ee; }
        .icon { width: 36px; height: 36px; border-radius: 8px; background: #e6f4ea; display: flex; align-items: center; justify-content: center; flex: none; }
        .icon svg { width: 19px; height: 19px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 15px; font-weight: 600; color: #15221a; }
        .meta { font-size: 12.5px; color: #7b8a81; margin-top: 2px; }
        .money { text-align: right; }
        .amt { font-size: 15px; font-weight: 600; color: #15221a; }
        .bal { font-size: 11.5px; color: #9aa6a0; margin-top: 2px; }
        .in { color: \(green); }
        """
        func row(_ icon: String, _ name: String, _ meta: String, _ amount: String, _ balance: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="icon">\##(glyph(icon, green))</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="money"><div class="amt\##(into ? " in" : "")">\##(amount)</div><div class="bal">\##(balance)</div></div></div>"##
        }
        let body = statusBar("#10251a") + """
        <div class="hello">Good morning, Alex</div>
        <div class="cards">
        <div class="acct"><div class="label">Checking ••1203</div><div class="figure">$2,481.07</div><div class="grey">Available</div></div>
        <div class="acct"><div class="label">Savings ••8890</div><div class="figure">$10,250.00</div></div>
        </div>
        <div class="head"><span>Transactions</span>\(glyph(Glyph.filter, "#10251a"))</div>
        \(row(Glyph.play, "YouTube Premium", "Nov 22 · Recurring", "-$13.99", "$2,481.07"))
        \(row(Glyph.fork, "Chipotle 1422", "Nov 21 · Debit card", "-$12.85", "$2,495.06"))
        \(row(Glyph.bank, "Payroll ACME CORP", "Nov 20 · Direct deposit", "+$1,850.00", "$2,507.91", into: true))
        \(row(Glyph.bike, "Peloton", "Nov 18 · Recurring", "-$44.00", "$657.91"))
        \(row(Glyph.send, "Zelle to Sam Lee", "Nov 17 · Transfer", "-$60.00", "$701.91"))
        """ + tabBar([("Home", Icon.home), ("Move money", Icon.arrows), ("Cards", Icon.card), ("Menu", Glyph.menu)],
                     accent: green, muted: "#8b968f")
        return page(background: "#ffffff", ink: "#10251a", line: "#e3e8e5", css: css, body: body)
    }()

    // MARK: - X2 A UK high-street bank's app, dark navy

    static let x2: String = {
        let css = """
        .title { font-size: 22px; font-weight: 600; padding: 8px 20px 0; }
        .code { font-size: 13px; color: #8f9bb8; padding: 3px 20px 0; }
        .balance { font-size: 40px; font-weight: 300; padding: 14px 20px 0; letter-spacing: -0.5px; }
        .avail { font-size: 14px; color: #8f9bb8; padding: 2px 20px 0; }
        .seg { display: flex; gap: 26px; padding: 22px 20px 0; border-bottom: 1px solid #22305a; }
        .seg span { font-size: 15px; color: #8f9bb8; padding-bottom: 10px; }
        .seg .on { color: #ffffff; font-weight: 600; border-bottom: 3px solid #5fd0b8; }
        .day { font-size: 14px; font-weight: 600; color: #c4cbe0; background: #131d3d; padding: 9px 20px; }
        .row { display: flex; align-items: center; padding: 12px 20px; border-bottom: 1px solid #1d2850; }
        .logo { width: 42px; height: 42px; border-radius: 21px; display: flex; align-items: center; justify-content: center;
                color: #fff; font-size: 16px; font-weight: 600; flex: none; }
        .logo svg { width: 21px; height: 21px; }
        .mid { flex: 1; margin-left: 13px; }
        .name { font-size: 17px; font-weight: 400; }
        .meta { font-size: 13.5px; color: #8f9bb8; margin-top: 3px; }
        .amt { font-size: 17px; font-weight: 500; }
        .in { color: #5fd0b8; }
        .chev { color: #5d6a91; font-size: 24px; margin-left: 10px; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div><span class="chev">›</span></div>"##
        }
        let body = statusBar("#ffffff") + """
        <div class="title">Current Account</div>
        <div class="code">20-00-00 · 12345678</div>
        <div class="balance">£1,482.16</div>
        <div class="avail">Available £1,982.16</div>
        <div class="seg"><span class="on">Transactions</span><span>Statements</span><span>Details</span></div>
        <div class="day">Monday 23 November</div>
        \(row("N", "#e50914", "Netflix.com", "Card payment", "-£10.99"))
        \(row(glyph(Glyph.basket, "#ffffff"), "#00539f", "Tesco Stores 2041", "Contactless", "-£23.40"))
        <div class="day">Friday 20 November</div>
        \(row("S", "#0072c9", "Sky Digital", "Direct Debit", "-£46.00"))
        \(row(glyph(Glyph.arrowDown, "#ffffff", width: "2"), "#3b4f86", "ACME Ltd", "Bank credit", "+£2,150.00", into: true))
        <div class="day">Wednesday 18 November</div>
        \(row("D+", "#0e2a8c", "Disney Plus", "Card payment", "-£7.99"))
        """ + tabBar([("Home", Icon.home), ("Payments", Icon.send), ("Cards", Icon.card), ("Help", Icon.help)],
                     accent: "#5fd0b8", muted: "#7f8bab")
        return page(background: "#0b1530", ink: "#f1f4fb", line: "#22305a", css: css, body: body)
    }()

    // MARK: - X3 A credit card's home with its figures in tiles, light

    static let x3: String = {
        let css = """
        .title { font-size: 19px; font-weight: 700; text-align: center; padding-top: 6px; }
        .tiles { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; padding: 18px 16px 0; }
        .tile { background: #f4f5f8; border-radius: 12px; padding: 12px 14px; }
        .tile .label { font-size: 12.5px; color: #6f7380; }
        .tile .figure { font-size: 21px; font-weight: 700; margin-top: 4px; color: #16181d; }
        .pay { margin: 14px 16px 0; height: 48px; border-radius: 12px; background: #16181d; color: #fff; font-size: 16px; font-weight: 600;
               display: flex; align-items: center; justify-content: center; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 20px 16px 4px; }
        .head span { font-size: 17px; font-weight: 700; }
        .head a { font-size: 14px; color: #3a5bd9; font-weight: 600; }
        .row { display: flex; align-items: center; padding: 9px 16px; border-bottom: 1px solid #eef0f3; }
        .icon { width: 34px; height: 34px; border-radius: 17px; background: #eef1fb; display: flex; align-items: center; justify-content: center; flex: none; }
        .icon svg { width: 18px; height: 18px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 13.5px; font-weight: 600; letter-spacing: 0.2px; color: #16181d; }
        .meta { font-size: 12px; color: #8a8e99; margin-top: 2px; }
        .amt { font-size: 15px; font-weight: 600; color: #16181d; margin-left: 8px; }
        .in { color: #1f9254; }
        """
        func row(_ icon: String, _ name: String, _ day: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="icon">\##(glyph(icon, "#3a5bd9"))</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(day)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let body = statusBar("#16181d") + """
        <div class="title">Platinum Card ••1234</div>
        <div class="tiles">
        <div class="tile"><div class="label">Current balance</div><div class="figure">$842.19</div></div>
        <div class="tile"><div class="label">Available credit</div><div class="figure">$4,157.81</div></div>
        <div class="tile"><div class="label">Minimum due</div><div class="figure">$35.00</div></div>
        <div class="tile"><div class="label">Due date</div><div class="figure">Dec 15</div></div>
        </div>
        <div class="pay">Pay card</div>
        <div class="head"><span>Recent activity</span><a>View all</a></div>
        \(row(Glyph.film, "HULU", "Nov 22", "$17.99"))
        \(row(Glyph.bag, "TRADER JOE S #552", "Nov 21", "$48.17"))
        \(row(Glyph.news, "NYTIMES*NYTIMES DISC", "Nov 20", "$17.00"))
        \(row(Glyph.car, "UBER *TRIP HELP.UBER.COM", "Nov 19", "$18.32"))
        \(row(Glyph.back, "AUTOPAY PAYMENT - THANK YOU", "Nov 15", "-$300.00", into: true))
        """ + tabBar([("Home", Icon.home), ("Activity", Icon.list), ("Offers", Glyph.tag), ("Account", Icon.person)],
                     accent: "#3a5bd9", muted: "#9a9eaa")
        return page(background: "#ffffff", ink: "#16181d", line: "#e6e8ec", css: css, body: body)
    }()

    // MARK: - X4 A Spanish bank's app, light with a blue accent

    static let x4: String = {
        let blue = "#0a5bd6"
        let css = """
        .top { background: \(blue); color: #fff; padding: 6px 20px 22px; }
        .top .status { padding-left: 16px; padding-right: 8px; }
        .title { font-size: 18px; font-weight: 600; margin-top: 4px; }
        .balance { font-size: 36px; font-weight: 700; margin-top: 12px; }
        .grey { font-size: 14px; color: #cfe0fb; margin-top: 2px; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 20px 20px 2px; }
        .head span { font-size: 18px; font-weight: 700; color: #102341; }
        .head a { font-size: 14px; color: \(blue); font-weight: 600; }
        .day { font-size: 12.5px; font-weight: 700; color: #6b7a90; padding: 14px 20px 4px; text-transform: none; }
        .row { display: flex; align-items: center; padding: 9px 20px; }
        .logo { width: 40px; height: 40px; border-radius: 12px; display: flex; align-items: center; justify-content: center;
                color: #fff; font-size: 17px; font-weight: 700; flex: none; }
        .logo svg { width: 20px; height: 20px; }
        .mid { flex: 1; margin-left: 12px; border-bottom: 1px solid #edf1f6; padding-bottom: 9px; }
        .name { font-size: 15.5px; font-weight: 500; color: #102341; }
        .meta { font-size: 12.5px; color: #7d8aa0; margin-top: 2px; }
        .amt { font-size: 15.5px; font-weight: 700; color: #102341; }
        .in { color: #128a4b; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = """
        <div class="top">\(statusBar(white))
        <div class="title">Cuenta Nómina</div>
        <div class="balance">1.204,33 €</div>
        <div class="grey">Saldo disponible</div></div>
        <div class="head"><span>Últimos movimientos</span><a>Ver todos</a></div>
        <div class="day">Hoy</div>
        \(row("N", "#e50914", "Netflix", "Recibo domiciliado", "-12,99 €"))
        \(row(glyph(Glyph.basket, white), "#1b9a59", "Mercadona", "Compra con tarjeta", "-54,30 €"))
        <div class="day">Ayer</div>
        \(row("S", "#1db954", "Spotify", "Recibo domiciliado", "-10,99 €"))
        \(row(glyph(Glyph.person, white), "#8a5cf6", "María López", "Bizum enviado", "-20,00 €"))
        <div class="day">viernes, 20 de noviembre</div>
        \(row(glyph(Glyph.briefcase, white), "#5b6b82", "ACME SL", "Nómina", "+1.950,00 €", into: true))
        \(row(glyph(Glyph.phone, white), "#0b9ad3", "Movistar", "Recibo domiciliado", "-39,90 €"))
        """ + tabBar([("Inicio", Icon.home), ("Cuentas", Icon.bank), ("Tarjetas", Icon.card), ("Más", Glyph.grid)],
                     accent: blue, muted: "#8994a6")
        return page(background: "#ffffff", ink: "#102341", line: "#e3e8ef", css: css, body: body)
    }()

    // MARK: - X5 A Japanese card's app, light

    static let x5: String = {
        let css = """
        .title { font-size: 17px; font-weight: 600; text-align: center; padding-top: 6px; }
        .hero { margin: 16px 16px 0; border-radius: 14px; background: linear-gradient(120deg, #fff4e5, #ffe7e0); padding: 18px 18px 16px; }
        .balance { font-size: 34px; font-weight: 700; color: #2b1d16; }
        .grey { font-size: 13px; color: #8b7d74; margin-top: 4px; }
        .day { font-size: 13px; font-weight: 600; color: #8b7d74; padding: 18px 18px 6px; }
        .row { display: flex; align-items: center; padding: 11px 18px; border-bottom: 1px solid #f1ece8; }
        .logo { width: 38px; height: 38px; border-radius: 19px; display: flex; align-items: center; justify-content: center;
                color: #fff; font-size: 16px; font-weight: 700; flex: none; }
        .logo svg { width: 20px; height: 20px; }
        .name { flex: 1; margin-left: 12px; font-size: 15.5px; font-weight: 500; color: #2b1d16; }
        .amt { font-size: 16px; font-weight: 600; color: #2b1d16; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ amount: String) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="name">\##(name)</div><div class="amt">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar("#2b1d16") + """
        <div class="title">ご利用明細</div>
        <div class="hero"><div class="balance">¥48,230</div><div class="grey">11月のご利用金額</div></div>
        <div class="day">11月22日(日)</div>
        \(row("N", "#e50914", "ネットフリックス", "¥1,490"))
        \(row(glyph(Glyph.cup, white), "#00704a", "スターバックス", "¥580"))
        <div class="day">11月20日(金)</div>
        \(row("S", "#1db954", "SPOTIFY", "¥980"))
        \(row(glyph(Glyph.cart, white), "#f37021", "セブン-イレブン", "¥648"))
        <div class="day">11月18日(水)</div>
        \(row("A", "#232f3e", "アマゾンプライム", "¥600"))
        """ + tabBar([("ホーム", Icon.home), ("明細", Icon.list), ("ポイント", Glyph.star), ("メニュー", Glyph.menu)],
                     accent: "#e4572e", muted: "#a0948c")
        return page(background: "#fffdfb", ink: "#2b1d16", line: "#efe8e3", css: css, body: body)
    }()

    // MARK: - X6 An Arabic bank's app, right to left, dark green

    static let x6: String = {
        let css = """
        .status { direction: ltr; }
        .title { font-size: 20px; font-weight: 700; padding: 8px 20px 0; }
        .balance { font-size: 34px; font-weight: 700; padding: 14px 20px 0; }
        .grey { font-size: 14px; color: #8fb3a3; padding: 2px 20px 0; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 24px 20px 4px; }
        .head span { font-size: 19px; font-weight: 700; }
        .head a { font-size: 14px; color: #c9a54a; font-weight: 600; }
        .day { font-size: 13.5px; color: #8fb3a3; font-weight: 600; padding: 14px 20px 4px; }
        .row { display: flex; align-items: center; padding: 10px 20px; border-bottom: 1px solid #16362b; }
        .logo { width: 42px; height: 42px; border-radius: 21px; display: flex; align-items: center; justify-content: center;
                color: #fff; font-size: 16px; font-weight: 700; flex: none; }
        .logo svg { width: 21px; height: 21px; }
        .mid { flex: 1; margin-right: 12px; }
        .name { font-size: 16px; font-weight: 600; }
        .meta { font-size: 13px; color: #8fb3a3; margin-top: 2px; }
        .amt { font-size: 15.5px; font-weight: 600; direction: ltr; }
        .in { color: #4fd18b; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")" dir="ltr">\##(amount)</div></div>"##
        }
        let white = "#ffffff"
        let body = statusBar(white) + """
        <div class="title">الحساب الجاري</div>
        <div class="balance" dir="ltr" style="text-align: right">12,480.55 ر.س</div>
        <div class="grey">الرصيد المتاح</div>
        <div class="head"><span>آخر العمليات</span><a>عرض الكل</a></div>
        <div class="day">اليوم</div>
        \(row("N", "#e50914", "Netflix", "شراء عبر الإنترنت", "-49.00 ر.س"))
        \(row(glyph(Glyph.cart, white), "#e3262f", "هايبر بنده", "شراء", "-230.50 ر.س"))
        <div class="day">أمس</div>
        \(row("S", "#1db954", "Spotify", "شراء عبر الإنترنت", "-21.99 ر.س"))
        \(row(glyph(Glyph.arrowDown, white, width: "2"), "#2c6e55", "راتب شركة أكمي", "إيداع", "+12,500.00 ر.س", into: true))
        <div class="day">20 نوفمبر 2026</div>
        \(row(glyph(Glyph.play, white), "#ff0000", "يوتيوب بريميوم", "شراء عبر الإنترنت", "-26.99 ر.س"))
        """ + tabBar([("الرئيسية", Icon.home), ("التحويلات", Icon.arrows), ("البطاقات", Icon.card), ("المزيد", Icon.dots)],
                     accent: "#c9a54a", muted: "#7f9d90")
        return page(background: "#0c241c", ink: "#eef6f2", line: "#16362b", css: css, body: body, direction: "rtl")
    }()
}
