import Foundation

// MARK: - The cancel guides
//
// For each service, the exact place it is cancelled and the exact steps, read from the company's own
// page on a day that is kept with it (`Resources/CancelGuides.json`). The file is made by
// `scripts/cancel/guides.py` from the research beside that script: every quote and button name in it was
// found on the page it cites, and a second reader checked each guide. The skill `pausely-new-service`
// says how to add or refresh one.
//
// Steps used to sit in the code (717 of them) and were taken out: no source, no date, English only. Here a
// step is a kind of press and the button's own words, so the sentence is in the reader's language and the
// button is called what the service calls it.

struct CancelGuide: Decodable, Equatable {
    /// How the company lets someone cancel.
    enum Way: String, Decodable {
        case online, app, email, phone, chat, form, letter, person, manager
        /// Sold only inside its phone app: a store bills it, and the store's steps are the steps.
        case store
        /// Free, or paid once: it never charges again.
        case none
    }

    /// What the link opens, most exact first.
    enum Opens: String, Decodable {
        case cancel, account, help, contact, site
    }

    enum Evidence: String, Decodable {
        /// The company's own page was read.
        case page
        /// Its page refuses programs; its words came from a search result.
        case search
        /// It publishes no way to cancel: the guide is its own support contact.
        case contact
        case none
    }

    enum Store: String, Decodable { case apple, google, amazon, roku }

    struct Notice: Decodable, Equatable {
        enum Unit: String, Decodable { case day, month }
        let count: Int
        let unit: Unit
    }

    struct Step: Decodable, Equatable {
        enum Action: String, Decodable, CaseIterable {
            case signIn, signInOwn, openApp, open, tap, arrow, choose, pick, scroll, turnOff, confirm, type
            case menu, profile, gear, more, pencil, pickPlan, reason, finish, resume, agree, save, owner, admin, each, browser, desktop, verify
            case call, email, chat, form, write, visit, ask, manager
            // How to reach them, where the page gives no number, address or form of its own to name.
            case number, card, agent, contract, typeAsked, fill, mailedForm, booked
            case returnItems = "return"

            /// Whether the step names something: a button, an address, a number.
            var namesSomething: Bool {
                switch self {
                case .signIn, .signInOwn, .openApp, .open, .tap, .arrow, .choose, .pick, .scroll, .turnOff, .confirm, .type, .call, .email, .chat, .form, .write: return true
                case .menu, .profile, .gear, .more, .pencil, .pickPlan, .reason, .finish, .resume, .agree, .save, .owner, .admin, .each, .browser, .desktop, .verify, .visit, .ask, .manager, .returnItems,
                     .number, .card, .agent, .contract, .typeAsked, .fill, .mailedForm, .booked: return false
                }
            }

            /// Whether what it names is written on a button or a heading.
            var quotesAButton: Bool { [.open, .tap, .arrow, .choose, .scroll, .turnOff, .confirm, .type].contains(self) }
        }

        let action: Action
        let target: String?

        private enum CodingKeys: String, CodingKey { case action = "do", target = "on" }
    }

    let name: String
    let way: Way
    let link: URL
    let opens: Opens
    let steps: [Step]
    let notice: Notice?
    /// True when it works to the end of the time paid for, false when it stops at once, nil when the page doesn't say.
    let worksToTheEnd: Bool?
    /// Stores the company says can bill for it instead.
    let stores: [Store]
    let source: URL
    let evidence: Evidence
    /// The one country the steps hold for (ISO 3166), or nil.
    let region: String?
    /// The day the source was read, "2026-12-23".
    let checked: String

    private enum CodingKeys: String, CodingKey {
        case name, way, link, opens, steps, notice, access, stores, source, evidence, region, checked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        way = try c.decode(Way.self, forKey: .way)
        link = try c.decode(URL.self, forKey: .link)
        opens = try c.decode(Opens.self, forKey: .opens)
        steps = try c.decodeIfPresent([Step].self, forKey: .steps) ?? []
        notice = try c.decodeIfPresent(Notice.self, forKey: .notice)
        worksToTheEnd = try c.decodeIfPresent(String.self, forKey: .access).map { $0 == "end" }
        stores = try c.decodeIfPresent([Store].self, forKey: .stores) ?? []
        source = try c.decodeIfPresent(URL.self, forKey: .source) ?? link
        evidence = try c.decode(Evidence.self, forKey: .evidence)
        region = try c.decodeIfPresent(String.self, forKey: .region)
        checked = try c.decode(String.self, forKey: .checked)
    }

    /// The day the source was read, at noon UTC so it is the same day everywhere.
    var checkedDate: Date? { PriceBook.day(checked) }

    /// The number to call or the address to write to, when that is how it is cancelled.
    var phoneLink: URL? {
        guard way == .phone, let number = target(of: .call) else { return nil }
        let dialled = number.filter { $0.isASCII && ($0.isNumber || $0 == "+") }
        return dialled.count >= 3 ? URL(string: "tel:\(dialled)") : nil
    }

    var emailAddress: String? {
        guard let address = target(of: .email), address.contains("@") else { return nil }
        return address
    }

    func target(of action: Step.Action) -> String? { steps.first { $0.action == action }?.target }
}

// MARK: - Who bills for it

extension CancelGuide {
    /// The stores that may bill for it and that Pausely has the steps for, by the names "Billed to" uses.
    var billers: [String] {
        stores.compactMap { store in
            switch store {
            case .apple: return "Apple"
            case .google: return "Google Play"
            case .amazon: return "Amazon"
            case .roku: return nil
            }
        }
    }

    /// Sold only in its phone app: the service itself bills nobody.
    @MainActor
    var isSoldOnlyInStores: Bool { way == .store || CancelHelp.isBilledOnlyByApple(name) }

    /// Whether there is anything to ask: a store beside the service itself, or more than one store.
    @MainActor
    var asksWhoBills: Bool { billers.count > (isSoldOnlyInStores ? 1 : 0) }
}

// MARK: - The book

struct CancelGuideBook: Decodable {
    let guides: [CancelGuide]
    /// By the name exactly as written, a service's own before another's second name.
    private let byName: [String: CancelGuide]
    private let matcher: ServiceMatcher

    private enum CodingKeys: String, CodingKey { case guides }

    init(from decoder: Decoder) throws {
        self.init(guides: try decoder.container(keyedBy: CodingKeys.self).decode([CancelGuide].self, forKey: .guides))
    }

    init(guides: [CancelGuide]) {
        self.guides = guides
        // "Flo" is the period tracker and "FLO" the Korean music service: only the capitals tell them apart.
        byName = Dictionary(guides.map { ($0.name, $0) } + guides.flatMap { guide in (CatalogData.otherNames[guide.name] ?? []).map { ($0, guide) } },
                            uniquingKeysWith: { first, _ in first })
        // The names people use for a service: the catalog's other names, and the known services' (their
        // plans too, "Netflix Premium"), all by the one matcher that never takes a name that only resembles.
        let known = Dictionary(ServiceDatabase.services.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        matcher = ServiceMatcher(services: guides.map { guide in
            SubscriptionService(id: known[guide.name]?.id ?? guide.name, name: guide.name, cancelURL: guide.link.absoluteString,
                                aliases: (CatalogData.otherNames[guide.name] ?? []) + (known[guide.name]?.aliases ?? []))
        })
    }

    /// The guide for a subscription with this name: the service itself, under any of its names, with or
    /// without its plan. Another company's guide is worse than none (see `ServiceMatcher`).
    func guide(named name: String) -> CancelGuide? {
        // Its own name first: "Brevo" and "Brevo Starter" are both rows, and two spellings of one name are one to the matcher.
        byName[name.trimmingCharacters(in: .whitespaces)] ?? matcher.service(for: name).flatMap { byName[$0.name] }
    }

    /// The book the app ships. Empty if the file is missing or unreadable, which a test rules out.
    static let shipped: CancelGuideBook = {
        guard let url = Bundle.main.url(forResource: "CancelGuides", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let book = try? JSONDecoder().decode(CancelGuideBook.self, from: data) else { return CancelGuideBook(guides: []) }
        return book
    }()
}

// MARK: - In words

extension CancelGuide.Step {
    /// The step as a sentence in the reader's language, around the button's own words.
    var sentence: String {
        let words = target ?? ""
        switch action {
        case .signIn: return L10n.string("Sign in at \(words).")
        case .signInOwn: return L10n.string("Sign in at your own \(words) address.")
        case .pick: return L10n.string("Choose \(words).")
        case .admin: return L10n.string("Only an administrator can cancel: sign in as one.")
        case .each: return L10n.string("Do the same for each one you have.")
        case .number: return L10n.string("Call the number shown on its page.")
        case .card: return L10n.string("Call the number on your membership card.")
        case .agent: return L10n.string("Call your insurance agent.")
        case .contract: return L10n.string("Send a letter to the address in your contract.")
        case .typeAsked: return L10n.string("Type what it asks for, to confirm.")
        case .fill: return L10n.string("Fill in the form it shows.")
        case .mailedForm: return L10n.string("Fill in the form they email you.")
        case .booked: return L10n.string("Take the call they book with you.")
        case .openApp: return L10n.string("Open the \(words) app and sign in.")
        case .open: return L10n.string("Open “\(words)”.")
        case .tap: return L10n.string("Tap “\(words)”.")
        case .choose: return L10n.string("Choose “\(words)”.")
        case .scroll: return L10n.string("Scroll down to “\(words)”.")
        case .turnOff: return L10n.string("Turn off “\(words)”.")
        case .confirm: return L10n.string("Confirm with “\(words)”.")
        case .type: return L10n.string("Type “\(words)” when it asks.")
        case .menu: return L10n.string("Open the menu.")
        case .profile: return L10n.string("Tap your profile picture or name.")
        case .gear: return L10n.string("Tap the settings icon.")
        case .more: return L10n.string("Tap the three dots.")
        case .pencil: return L10n.string("Tap the pencil, which means edit.")
        case .arrow: return L10n.string("Tap the arrow beside “\(words)”.")
        case .pickPlan: return L10n.string("Choose the plan you want to cancel.")
        case .reason: return L10n.string("Choose a reason if it asks.")
        case .finish: return L10n.string("Follow the last steps until it says it's cancelled.")
        case .resume: return L10n.string("If it's paused, resume it first.")
        case .agree: return L10n.string("Tick the box to agree.")
        case .save: return L10n.string("Save the change.")
        case .owner: return L10n.string("Only the account's owner can cancel: sign in as the owner.")
        case .browser: return L10n.string("Use a web browser. Its app can't cancel.")
        case .desktop: return L10n.string("Ask for the desktop website in the browser's page menu.")
        case .verify: return L10n.string("Enter your password or email address again if it asks.")
        case .call: return L10n.string("Call \(L10n.leftToRight(words)).")
        case .email: return L10n.string("Write to \(L10n.leftToRight(words)).")
        case .chat: return L10n.string("Open the chat: \(words).")
        case .form: return L10n.string("Fill in the form: \(words).")
        case .write: return L10n.string("Send a letter to \(L10n.leftToRight(words)).")
        case .visit: return L10n.string("Go to your club or branch in person.")
        case .ask: return L10n.string("Ask them to cancel it and to confirm that in writing.")
        case .manager: return L10n.string("Tell your account manager in writing that you won't renew.")
        case .returnItems: return L10n.string("Return any equipment they lent you.")
        }
    }
}

extension CancelGuide {
    /// What the main button opens, said as exactly as it is known.
    var openLabel: String {
        switch opens {
        case .cancel: return L10n.string("Open cancellation page")
        case .account: return L10n.string("Open your account page")
        case .help: return L10n.string("Open its cancellation instructions")
        case .contact: return L10n.string("Open its contact page")
        case .site: return L10n.string("Open website")
        }
    }

    /// "30 days", "2 months", in the reader's language and plural forms.
    static func length(_ notice: Notice, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = notice.unit == .day ? [.day] : [.month]
        let parts = notice.unit == .day ? DateComponents(day: notice.count) : DateComponents(month: notice.count)
        return formatter.string(from: parts) ?? L10n.number(notice.count)
    }

    /// What the person should know beside the steps, each one something the company's page says.
    func facts(readerRegion: String?, locale: Locale = L10n.locale) -> [String] {
        var facts: [String] = []
        if evidence == .contact { facts.append(L10n.string("\(name) doesn't say on its site how to cancel. This is its own support contact.")) }
        if let notice { facts.append(L10n.string("Notice needed before it renews: \(Self.length(notice, locale: locale)).")) }
        if let worksToTheEnd {
            facts.append(worksToTheEnd ? L10n.string("It keeps working until the end of the time you paid for.")
                                       : L10n.string("It stops working as soon as it's cancelled."))
        }
        if let region, region != readerRegion, let country = locale.localizedString(forRegionCode: region) {
            facts.append(L10n.string("Country these steps are for: \(country)."))
        }
        // The names are as the page that was read writes them, mostly in English; the site may greet a
        // German reader in German.
        if locale.language.languageCode?.identifier != "en", steps.contains(where: \.action.quotesAButton) {
            facts.append(L10n.string("The button names are the ones on its help page. You may see them in your language."))
        }
        return facts
    }

    /// "From help.netflix.com, checked Dec 23."
    func proof(locale: Locale = L10n.locale, now: Date = Date()) -> String? {
        guard let day = checkedDate, let host = source.host else { return nil }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return L10n.string("From \(site), checked \(DayText.date(day, locale: locale, now: now)).")
    }
}
