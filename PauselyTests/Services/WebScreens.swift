import Foundation

/// The graphical batch (W1 to W6), each a whole phone screen as a local web page: a status bar with its glyphs, logos
/// (coloured shapes holding an initial, a monogram or a glyph), names in a medium weight, grey sublines, amounts at the
/// right, hairlines, pills, chevrons, buttons with icons and a tab bar of icons with labels. Inline CSS and SVG, system
/// fonts, nothing fetched. The texts are the coordinator's, character for character.
enum WebScreens {

    // MARK: - Shared parts

    /// The page around a screen's body, 402 points wide and 874 tall.
    static func page(background: String, ink: String, line: String, css: String, body: String, direction: String = "ltr") -> String {
        """
        <!doctype html><html dir="\(direction)"><head><meta charset="utf-8"><meta name="viewport" content="width=402, initial-scale=1">
        <style>
        * { box-sizing: border-box; margin: 0; padding: 0; }
        html, body { width: 402px; height: 874px; overflow: hidden; }
        body { position: relative; background: \(background); color: \(ink); font-family: -apple-system, system-ui, sans-serif;
               -webkit-font-smoothing: antialiased; --line: \(line); }
        .status { height: 54px; display: flex; justify-content: space-between; align-items: center; padding: 16px 28px 0 36px;
                  font-weight: 600; font-size: 17px; letter-spacing: -0.2px; }
        .glyphs { display: flex; gap: 6px; align-items: center; }
        .tabs { position: absolute; left: 0; right: 0; bottom: 0; height: 86px; display: flex; justify-content: space-around;
                padding-top: 9px; border-top: 0.5px solid var(--line); background: \(background); }
        .tab { display: flex; flex-direction: column; align-items: center; gap: 3px; font-size: 10.5px; font-weight: 500; width: 80px; }
        .tab svg { width: 26px; height: 26px; }
        \(css)
        </style></head><body>\(body)</body></html>
        """
    }

    /// The time at the left, the signal, Wi-Fi and battery glyphs at the right.
    static func statusBar(_ color: String) -> String {
        """
        <div class="status"><span>9:41</span><span class="glyphs">
        <svg width="19" height="12" viewBox="0 0 19 12"><rect x="0" y="8" width="3.2" height="4" rx="1" fill="\(color)"/><rect x="5" y="5.5" width="3.2" height="6.5" rx="1" fill="\(color)"/><rect x="10" y="3" width="3.2" height="9" rx="1" fill="\(color)"/><rect x="15" y="0" width="3.2" height="12" rx="1" fill="\(color)"/></svg>
        <svg width="17" height="12" viewBox="0 0 17 12"><path d="M8.5 11.5 L6 8.9 A3.6 3.6 0 0 1 11 8.9 Z" fill="\(color)"/><path d="M3.6 6.6 A7 7 0 0 1 13.4 6.6 L12 8 A5 5 0 0 0 5 8 Z" fill="\(color)"/><path d="M1 4 A10.8 10.8 0 0 1 16 4 L14.6 5.4 A8.8 8.8 0 0 0 2.4 5.4 Z" fill="\(color)"/></svg>
        <svg width="27" height="13" viewBox="0 0 27 13"><rect x="0.5" y="0.5" width="23" height="12" rx="3.5" fill="none" stroke="\(color)" stroke-opacity="0.4"/><rect x="2.5" y="2.5" width="19" height="8" rx="2" fill="\(color)"/><path d="M25 4.5 A2 2 0 0 1 25 8.5 Z" fill="\(color)" fill-opacity="0.4"/></svg>
        </span></div>
        """
    }

    /// A tab bar: an icon over each label, the first tab in the accent colour.
    static func tabBar(_ tabs: [(label: String, icon: String)], accent: String, muted: String) -> String {
        let items = tabs.enumerated().map { index, tab in
            let color = index == 0 ? accent : muted
            return ##"<div class="tab" style="color: \##(color)"><svg viewBox="0 0 24 24" fill="none" stroke="\##(color)" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">\##(tab.icon)</svg><span>\##(tab.label)</span></div>"##
        }.joined()
        return ##"<div class="tabs">\##(items)</div>"##
    }

    /// Icon paths drawn in a 24-point box.
    enum Icon {
        static let home = ##"<path d="M3 11 L12 3.5 L21 11"/><path d="M5.5 9.5 V20 H10 V14.5 H14 V20 H18.5 V9.5"/>"##
        static let arrows = ##"<path d="M4 8 H18 M14 4 L18 8 L14 12"/><path d="M20 16 H6 M10 12 L6 16 L10 20"/>"##
        static let card = ##"<rect x="2.5" y="5" width="19" height="14" rx="2.5"/><path d="M2.5 10 H21.5 M6 15 H10"/>"##
        static let dots = ##"<circle cx="5" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="19" cy="12" r="1.3" fill="currentColor"/>"##
        static let chart = ##"<path d="M4 20 V12 M10 20 V6 M16 20 V10 M22 20 H2"/>"##
        static let send = ##"<path d="M21 3 L3 10.5 L10.5 13.5 L13.5 21 Z"/><path d="M10.5 13.5 L21 3"/>"##
        static let help = ##"<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5 A2.6 2.6 0 0 1 14.6 10 C14.6 11.8 12 12 12 14"/><circle cx="12" cy="17" r="0.6" fill="currentColor"/>"##
        static let list = ##"<path d="M8 6 H21 M8 12 H21 M8 18 H21"/><circle cx="4" cy="6" r="1" fill="currentColor"/><circle cx="4" cy="12" r="1" fill="currentColor"/><circle cx="4" cy="18" r="1" fill="currentColor"/>"##
        static let gift = ##"<rect x="3" y="9" width="18" height="12" rx="1.5"/><path d="M12 9 V21 M3 13 H21 M12 9 C10 5 6 5 7 8 C7.6 9 12 9 12 9 C12 9 16.4 9 17 8 C18 5 14 5 12 9"/>"##
        static let person = ##"<circle cx="12" cy="8" r="4"/><path d="M4 21 C4.8 16.5 8 14.5 12 14.5 C16 14.5 19.2 16.5 20 21"/>"##
        static let euro = ##"<circle cx="12" cy="12" r="9"/><path d="M15.5 8.2 A4.6 4.6 0 1 0 15.5 15.8 M7 10.5 H13 M7 13.5 H12.5"/>"##
        static let inbox = ##"<path d="M3 13 L5.5 5 H18.5 L21 13 V19 H3 Z"/><path d="M3 13 H8 L9.5 15.5 H14.5 L16 13 H21"/>"##
        static let bank = ##"<path d="M3 9.5 L12 4 L21 9.5 Z M5 10 V18 M9.5 10 V18 M14.5 10 V18 M19 10 V18 M3 20.5 H21"/>"##
        static let doc = ##"<path d="M6 3 H14.5 L19 7.5 V21 H6 Z"/><path d="M14 3 V8 H19 M9 12.5 H16 M9 16.5 H14"/>"##
        static let down = ##"<path d="M12 4 V17 M6.5 11.5 L12 17 L17.5 11.5 M5 20.5 H19"/>"##
    }

    // MARK: - W1 A US bank app, dark

    static let w1: String = {
        let css = """
        .title { text-align: center; font-size: 17px; font-weight: 600; margin-top: 6px; }
        .balance { text-align: center; font-size: 40px; font-weight: 700; margin-top: 22px; letter-spacing: -0.5px; }
        .sub { text-align: center; font-size: 14px; color: #8b93a1; margin-top: 4px; }
        .actions { display: flex; justify-content: center; gap: 38px; margin: 24px 0 26px; }
        .action { display: flex; flex-direction: column; align-items: center; gap: 7px; font-size: 13px; font-weight: 500; color: #d6dbe3; }
        .btn { width: 52px; height: 52px; border-radius: 26px; background: #1c2633; display: flex; align-items: center; justify-content: center; }
        .btn svg { width: 24px; height: 24px; }
        .card { margin: 0 14px; background: #121922; border-radius: 16px; padding: 4px 0; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 14px 16px 8px; }
        .head span { font-size: 18px; font-weight: 700; }
        .head a { font-size: 15px; color: #4c9bff; font-weight: 500; }
        .row { display: flex; align-items: center; padding: 11px 16px; border-top: 0.5px solid #253041; }
        .logo { width: 40px; height: 40px; border-radius: 20px; display: flex; align-items: center; justify-content: center; color: #fff;
                font-weight: 700; font-size: 17px; flex: none; }
        .logo svg { width: 22px; height: 22px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16px; font-weight: 500; }
        .meta { font-size: 13px; color: #8b93a1; margin-top: 2px; display: flex; align-items: center; gap: 6px; }
        .pill { font-size: 11px; font-weight: 600; color: #f5c451; background: #3a3016; border-radius: 9px; padding: 1px 7px; }
        .amt { font-size: 16px; font-weight: 600; }
        .in { color: #34c77b; }
        """
        let cup = ##"<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round"><path d="M5 9 H17 V14 A5 5 0 0 1 12 19 H10 A5 5 0 0 1 5 14 Z"/><path d="M17 10.5 H18.5 A2.2 2.2 0 0 1 18.5 15 H17"/><path d="M8 3.5 C7 5 9 5.5 8 7 M12 3.5 C11 5 13 5.5 12 7"/></svg>"##
        let arrow = ##"<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 5 V19 M6 13 L12 19 L18 13"/></svg>"##
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let body = statusBar("#ffffff") + """
        <div class="title">Everyday Checking ••4821</div>
        <div class="balance">$3,912.40</div><div class="sub">Available balance</div>
        <div class="actions">
        <div class="action"><div class="btn"><svg viewBox="0 0 24 24" fill="none" stroke="#4c9bff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">\(Icon.arrows)</svg></div>Transfer</div>
        <div class="action"><div class="btn"><svg viewBox="0 0 24 24" fill="none" stroke="#4c9bff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">\(Icon.doc)</svg></div>Pay bills</div>
        <div class="action"><div class="btn"><svg viewBox="0 0 24 24" fill="none" stroke="#4c9bff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">\(Icon.down)</svg></div>Deposit</div>
        </div>
        <div class="card"><div class="head"><span>Recent transactions</span><a>See all</a></div>
        \(row("N", "#e50914", "Netflix", ##"Nov 22 <span class="pill">Pending</span>"##, "-$15.49"))
        \(row(cup, "#00704a", "Starbucks", "Nov 21", "-$6.45"))
        \(row("S", "#1db954", "Spotify", "Nov 20", "-$11.99"))
        \(row(arrow, "#2f6fdf", "Direct Deposit ACME INC", "Nov 20", "+$1,850.00", into: true))
        \(row("PF", "#6b3fd4", "Planet Fitness", "Nov 18", "-$24.99"))
        </div>
        """ + tabBar([("Accounts", Icon.bank), ("Transfer", Icon.arrows), ("Cards", Icon.card), ("More", Icon.dots)],
                     accent: "#4c9bff", muted: "#7d8694")
        return page(background: "#0b0f14", ink: "#f2f4f7", line: "#253041", css: css, body: body)
    }()

    // MARK: - W2 A UK app bank, light with a coral accent

    static let w2: String = {
        let css = """
        .balance { text-align: center; font-size: 44px; font-weight: 700; margin-top: 30px; letter-spacing: -0.8px; }
        .sub { text-align: center; font-size: 15px; color: #8a8f98; margin-top: 4px; }
        .tile { margin: 22px 16px 6px; background: #fff4f1; border-radius: 14px; padding: 14px 16px; }
        .tile .line { display: flex; justify-content: space-between; font-size: 15px; font-weight: 500; }
        .bar { height: 6px; border-radius: 3px; background: #ffd9d1; margin-top: 12px; overflow: hidden; }
        .bar div { width: 72%; height: 6px; background: #ff6f59; }
        .day { display: flex; justify-content: space-between; padding: 16px 18px 6px; font-size: 13px; font-weight: 600; color: #8a8f98; }
        .row { display: flex; align-items: center; padding: 10px 18px; border-bottom: 0.5px solid #ececef; }
        .logo { width: 38px; height: 38px; border-radius: 10px; display: flex; align-items: center; justify-content: center;
                font-weight: 700; font-size: 15px; color: #fff; flex: none; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16px; font-weight: 500; color: #1d1f24; }
        .meta { font-size: 13px; color: #8a8f98; margin-top: 2px; }
        .amt { font-size: 16px; font-weight: 600; color: #1d1f24; }
        .in { color: #1f9d55; }
        .chev { color: #c3c6cc; font-size: 22px; margin-left: 8px; font-weight: 400; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ amount: String, meta: String? = nil, into: Bool = false) -> String {
            let sub = meta.map { ##"<div class="meta">\##($0)</div>"## } ?? ""
            return ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div>\##(sub)</div><div class="amt\##(into ? " in" : "")">\##(amount)</div><span class="chev">›</span></div>"##
        }
        let body = statusBar("#1d1f24") + """
        <div class="balance">£1,482.16</div><div class="sub">Personal Account</div>
        <div class="tile"><div class="line"><span>Spent this month</span><span>£1,204.50</span></div><div class="bar"><div></div></div></div>
        <div class="day"><span>Today</span><span>-£16.98</span></div>
        \(row("N", "#e50914", "Netflix", "-£10.99"))
        \(row("T", "#00539f", "Tesco", "-£5.99"))
        <div class="day"><span>Yesterday</span><span>-£24.99</span></div>
        \(row("PG", "#24272e", "PureGym", "-£24.99", meta: "Direct Debit"))
        <div class="day"><span>Friday 20 November</span><span>+£2,142.01</span></div>
        \(row("A", "#7a7f89", "ACME LTD", "+£2,150.00", meta: "Salary", into: true))
        \(row("A", "#f7991c", "Audible", "-£7.99"))
        """ + tabBar([("Home", Icon.home), ("Trends", Icon.chart), ("Payments", Icon.send), ("Help", Icon.help)],
                     accent: "#ff6f59", muted: "#9a9ea6")
        return page(background: "#ffffff", ink: "#1d1f24", line: "#e4e5e8", css: css, body: body)
    }()

    // MARK: - W3 A credit card's home, dark blue

    static let w3: String = {
        let css = """
        .plastic { margin: 10px 22px 0; height: 150px; border-radius: 16px; padding: 18px 22px; color: #fff;
                   background: linear-gradient(135deg, #3d6ee8 0%, #6b3fd4 55%, #b14bd6 100%); position: relative; }
        .chip { width: 40px; height: 30px; border-radius: 6px; background: linear-gradient(135deg, #f3d48a, #c89b3c); }
        .number { position: absolute; left: 22px; bottom: 46px; font-size: 18px; letter-spacing: 2px; font-weight: 500; }
        .holder { position: absolute; left: 22px; bottom: 18px; font-size: 12.5px; letter-spacing: 1.5px; font-weight: 600; opacity: 0.92; }
        .box { margin: 14px 16px 0; background: #11244d; border-radius: 14px; padding: 2px 16px; }
        .box .line { display: flex; justify-content: space-between; padding: 7px 0; font-size: 14.5px; border-bottom: 0.5px solid #23396a; }
        .box .line:last-child { border-bottom: none; }
        .box .line span:first-child { color: #a9b8d8; }
        .box .line span:last-child { font-weight: 600; }
        .pay { margin: 12px 16px 0; height: 44px; border-radius: 22px; background: #4f8dff; color: #fff; font-size: 16px; font-weight: 600;
               display: flex; align-items: center; justify-content: center; gap: 8px; }
        .pay svg { width: 20px; height: 20px; }
        .head { padding: 14px 18px 4px; font-size: 18px; font-weight: 700; }
        .row { display: flex; align-items: center; padding: 6px 18px; border-bottom: 0.5px solid #1d3263; }
        .icon { width: 36px; height: 36px; border-radius: 18px; background: #1b3470; display: flex; align-items: center; justify-content: center; flex: none; }
        .icon svg { width: 19px; height: 19px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 14px; font-weight: 500; white-space: nowrap; }
        .meta { font-size: 12.5px; color: #93a3c6; margin-top: 1px; }
        .amt { font-size: 15px; font-weight: 600; margin-left: 8px; }
        .in { color: #46d68c; }
        """
        func glyph(_ path: String) -> String {
            ##"<svg viewBox="0 0 24 24" fill="none" stroke="#9cc0ff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">\##(path)</svg>"##
        }
        let film = glyph(##"<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M7 5 V19 M17 5 V19 M3 9.5 H7 M3 14.5 H7 M17 9.5 H21 M17 14.5 H21"/>"##)
        let basket = glyph(##"<path d="M3 9 H21 L19 19 H5 Z"/><path d="M8 9 L11 4 M16 9 L13 4 M9 13 V16 M15 13 V16"/>"##)
        let fuel = glyph(##"<path d="M5 20 V5 A1.5 1.5 0 0 1 6.5 3.5 H12.5 A1.5 1.5 0 0 1 14 5 V20 M3.5 20 H15.5 M5 10 H14"/><path d="M14 8 L17.5 10.5 V17 A1.5 1.5 0 0 0 20.5 17 V9 L18 6.5"/>"##)
        let apple = glyph(##"<path d="M12 7.5 C10 6 6 6.5 6 11 C6 15.5 9 20 10.5 20 C11.5 20 11.7 19.4 12 19.4 C12.3 19.4 12.5 20 13.5 20 C15 20 18 15.5 18 11 C18 6.5 14 6 12 7.5 Z"/><path d="M12 7.5 C12 5.5 13 4 15 3.5"/>"##)
        let back = glyph(##"<path d="M20 12 H5 M11 6 L5 12 L11 18"/>"##)
        func row(_ icon: String, _ name: String, _ day: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="icon">\##(icon)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(day)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let body = statusBar("#ffffff") + """
        <div class="plastic"><div class="chip"></div><div class="number">•••• 4821</div><div class="holder">ALEX MORGAN</div></div>
        <div class="box">
        <div class="line"><span>Current balance</span><span>$842.19</span></div>
        <div class="line"><span>Available credit</span><span>$4,157.81</span></div>
        <div class="line"><span>Minimum payment due</span><span>$35.00</span></div>
        <div class="line"><span>Payment due date</span><span>Dec 15</span></div>
        </div>
        <div class="pay"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">\(Icon.card)</svg>Make a payment</div>
        <div class="head">Recent activity</div>
        \(row(film, "HULU", "Nov 22", "$17.99"))
        \(row(basket, "WHOLEFDS MKT 10234", "Nov 21", "$64.12"))
        \(row(fuel, "SHELL OIL 57444", "Nov 20", "$41.20"))
        \(row(apple, "APPLE.COM/BILL", "Nov 19", "$2.99"))
        \(row(back, "PAYMENT RECEIVED - THANK YOU", "Nov 15", "-$300.00", into: true))
        """ + tabBar([("Home", Icon.home), ("Activity", Icon.list), ("Rewards", Icon.gift), ("Account", Icon.person)],
                     accent: "#6fa3ff", muted: "#7f8fb3")
        return page(background: "#0a1a3a", ink: "#f3f6fc", line: "#1d3263", css: css, body: body)
    }()

    // MARK: - W4 A German app bank, light with a red accent

    static let w4: String = {
        let css = """
        .title { font-size: 28px; font-weight: 700; padding: 8px 18px 0; }
        .iban { font-size: 13px; color: #8c8f96; padding: 4px 18px 0; letter-spacing: 0.3px; }
        .balance { font-size: 34px; font-weight: 700; padding: 10px 18px 0; letter-spacing: -0.4px; }
        .segments { display: flex; margin: 18px 18px 0; background: #f0f0f2; border-radius: 9px; padding: 3px; }
        .segments div { flex: 1; text-align: center; font-size: 14px; font-weight: 600; padding: 7px 0; border-radius: 7px; color: #5e6168; }
        .segments .on { background: #fff; color: #1b1c1f; box-shadow: 0 1px 3px rgba(0,0,0,0.12); }
        .search { margin: 12px 18px 6px; height: 38px; border-radius: 10px; background: #f0f0f2; display: flex; align-items: center; gap: 8px;
                  padding: 0 12px; color: #9a9da4; font-size: 15px; }
        .search svg { width: 17px; height: 17px; }
        .row { display: flex; align-items: center; padding: 11px 18px; border-bottom: 0.5px solid #ebebee; }
        .square { width: 38px; height: 38px; border-radius: 9px; background: #fdecec; display: flex; align-items: center; justify-content: center; flex: none; }
        .square svg { width: 20px; height: 20px; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 15.5px; font-weight: 500; color: #1b1c1f; }
        .meta { font-size: 12.5px; color: #8c8f96; margin-top: 2px; }
        .amt { font-size: 15.5px; font-weight: 600; color: #d0021b; }
        .in { color: #1e8e3e; }
        """
        func glyph(_ path: String) -> String {
            ##"<svg viewBox="0 0 24 24" fill="none" stroke="#e30613" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">\##(path)</svg>"##
        }
        let music = glyph(##"<path d="M9 18 V6 L20 4 V16"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/>"##)
        let cart = glyph(##"<path d="M3 4 H5.5 L8 15 H18 L20.5 7.5 H6.5"/><circle cx="9" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/>"##)
        let phone = glyph(##"<rect x="7" y="2.5" width="10" height="19" rx="2"/><path d="M11 18.5 H13"/>"##)
        let briefcase = glyph(##"<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M9 7 V5 A1 1 0 0 1 10 4 H14 A1 1 0 0 1 15 5 V7 M3 12.5 H21"/>"##)
        let play = glyph(##"<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M10 9 L15 12 L10 15 Z"/>"##)
        func row(_ glyph: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="square">\##(glyph)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let body = statusBar("#1b1c1f") + """
        <div class="title">Girokonto</div>
        <div class="iban">DE12 3456 7890 1234 5678 90</div>
        <div class="balance">2.341,55 EUR</div>
        <div class="segments"><div class="on">Umsätze</div><div>Details</div></div>
        <div class="search"><svg viewBox="0 0 24 24" fill="none" stroke="#9a9da4" stroke-width="2.2" stroke-linecap="round"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5 L20 20"/></svg>Suchen</div>
        \(row(music, "Spotify AB", "Lastschrift · 22.11.", "-10,99 EUR"))
        \(row(cart, "EDEKA Markt", "Kartenzahlung · 21.11.", "-34,20 EUR"))
        \(row(phone, "Vodafone GmbH", "Lastschrift · 20.11.", "-39,99 EUR"))
        \(row(briefcase, "ACME GmbH", "Gehalt · 15.11.", "+2.850,00 EUR", into: true))
        \(row(play, "Netflix International B.V.", "Lastschrift · 12.11.", "-13,99 EUR"))
        """ + tabBar([("Finanzen", Icon.euro), ("Überweisung", Icon.send), ("Postfach", Icon.inbox), ("Mehr", Icon.dots)],
                     accent: "#e30613", muted: "#8c8f96")
        return page(background: "#ffffff", ink: "#1b1c1f", line: "#e5e5e8", css: css, body: body)
    }()

    // MARK: - W5 A bank's website on a phone, light

    static let w5: String = {
        let css = """
        .browser { height: 50px; background: #f2f2f4; display: flex; align-items: center; justify-content: center; border-bottom: 0.5px solid #d9d9de; }
        .field { width: 300px; height: 34px; border-radius: 10px; background: #e4e4e9; display: flex; align-items: center; justify-content: center;
                 gap: 6px; font-size: 15px; color: #27282c; }
        .field svg { width: 12px; height: 14px; }
        .site { padding: 0 12px; }
        h1 { font-size: 24px; font-weight: 700; margin: 18px 0 14px; color: #1a2b4a; }
        .controls { display: flex; gap: 8px; align-items: center; margin-bottom: 14px; }
        .select { border: 1px solid #c8ccd4; border-radius: 6px; padding: 7px 9px; font-size: 13px; color: #333; background: #fff; }
        .download { margin-left: auto; background: #1a5dab; color: #fff; border-radius: 6px; padding: 8px 11px; font-size: 13px; font-weight: 600;
                    display: flex; align-items: center; gap: 5px; }
        .download svg { width: 14px; height: 14px; }
        table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
        th { text-align: left; background: #1a2b4a; color: #fff; font-weight: 600; padding: 8px 5px; }
        td { padding: 9px 5px; vertical-align: top; color: #222; }
        tr:nth-child(even) td { background: #f1f4f9; }
        .num { text-align: right; white-space: nowrap; }
        .date { white-space: nowrap; }
        .in { color: #17803d; }
        .footer { text-align: center; font-size: 13px; color: #555; margin-top: 16px; }
        """
        func row(_ date: String, _ words: String, _ amount: String, _ balance: String, into: Bool = false) -> String {
            ##"<tr><td class="date">\##(date)</td><td>\##(words)</td><td class="num\##(into ? " in" : "")">\##(amount)</td><td class="num">\##(balance)</td></tr>"##
        }
        let body = """
        <div style="height: 54px; background: #f2f2f4">\(statusBar("#111111"))</div>
        <div class="browser"><div class="field"><svg viewBox="0 0 12 14"><rect x="1" y="6" width="10" height="7.5" rx="1.5" fill="#27282c"/><path d="M3 6 V4.2 A3 3 0 0 1 9 4.2 V6" fill="none" stroke="#27282c" stroke-width="1.6"/></svg>onlinebanking.example</div></div>
        <div class="site">
        <h1>Account activity</h1>
        <div class="controls"><div class="select">Last 30 days ▾</div><div class="select">All transactions ▾</div>
        <div class="download"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">\(Icon.down)</svg>Download</div></div>
        <table><tr><th>Date</th><th>Description</th><th class="num">Amount</th><th class="num">Balance</th></tr>
        \(row("11/22/2026", "NETFLIX.COM", "-$15.49", "$3,896.91"))
        \(row("11/21/2026", "CHECKCARD 1120 TRADER JOE S #552", "-$48.17", "$3,912.40"))
        \(row("11/20/2026", "ACME INC DES:PAYROLL", "+$1,850.00", "$3,960.57", into: true))
        \(row("11/19/2026", "SPOTIFY USA", "-$11.99", "$2,110.57"))
        \(row("11/17/2026", "ATM WITHDRAWAL 0042 MAIN ST", "-$60.00", "$2,122.56"))
        </table>
        <div class="footer">Page 1 of 4</div>
        </div>
        """
        return page(background: "#ffffff", ink: "#222222", line: "#d9d9de", css: css, body: body)
    }()

    // MARK: - W6 A French app bank, dark

    static let w6: String = {
        let css = """
        .title { font-size: 17px; font-weight: 600; text-align: center; margin-top: 6px; color: #e9eaee; }
        .balance { font-size: 38px; font-weight: 700; text-align: center; margin-top: 20px; letter-spacing: -0.4px; }
        .sub { font-size: 14px; color: #8e93a0; text-align: center; margin-top: 3px; }
        .head { display: flex; justify-content: space-between; align-items: baseline; padding: 26px 18px 4px; }
        .head span { font-size: 19px; font-weight: 700; }
        .head a { font-size: 15px; color: #ff8a3d; font-weight: 600; }
        .day { padding: 14px 18px 4px; font-size: 13px; color: #8e93a0; font-weight: 600; }
        .row { display: flex; align-items: center; padding: 9px 18px; border-bottom: 0.5px solid #262a33; }
        .logo { width: 40px; height: 40px; border-radius: 20px; display: flex; align-items: center; justify-content: center;
                font-weight: 700; font-size: 15px; color: #fff; flex: none; }
        .mid { flex: 1; margin-left: 12px; }
        .name { font-size: 16px; font-weight: 500; }
        .meta { font-size: 13px; color: #8e93a0; margin-top: 2px; }
        .amt { font-size: 16px; font-weight: 600; }
        .in { color: #3ccf7e; }
        """
        func row(_ logo: String, _ color: String, _ name: String, _ meta: String, _ amount: String, into: Bool = false) -> String {
            ##"<div class="row"><div class="logo" style="background: \##(color)">\##(logo)</div><div class="mid"><div class="name">\##(name)</div><div class="meta">\##(meta)</div></div><div class="amt\##(into ? " in" : "")">\##(amount)</div></div>"##
        }
        let body = statusBar("#ffffff") + """
        <div class="title">Compte courant</div>
        <div class="balance">1 204,33 €</div><div class="sub">Solde disponible</div>
        <div class="head"><span>Dernières opérations</span><a>Tout voir</a></div>
        <div class="day">Aujourd'hui</div>
        \(row("N", "#e50914", "Netflix", "Paiement par carte", "−13,49 €"))
        \(row("C", "#1e5bc6", "Carrefour Market", "Paiement par carte", "−27,80 €"))
        <div class="day">Hier</div>
        \(row("C+", "#000000; box-shadow: 0 0 0 1.5px #5b606b", "Canal+", "Prélèvement", "−27,99 €"))
        <div class="day">vendredi 20 novembre</div>
        \(row("D", "#4b5563", "Virement de M. Dupont", "Virement reçu", "+300,00 €", into: true))
        \(row("F", "#cd1e25", "Free Mobile", "Prélèvement", "−19,99 €"))
        """ + tabBar([("Comptes", Icon.home), ("Virements", Icon.arrows), ("Cartes", Icon.card), ("Plus", Icon.dots)],
                     accent: "#ff8a3d", muted: "#7c8190")
        return page(background: "#101217", ink: "#f4f5f7", line: "#262a33", css: css, body: body)
    }()
}
