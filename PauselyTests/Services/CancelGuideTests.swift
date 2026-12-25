import XCTest
@testable import Pausely

/// The owner's rule of 2026-12-22: every service has the exact page where it is cancelled, "not the page
/// itself but cancel page", and where no link can get there, exact steps of its own. The guides come from
/// `scripts/cancel/guides.py`; the skill `pausely-new-service` says how one is written and checked.
@MainActor
final class CancelGuideTests: XCTestCase {

    private var book: CancelGuideBook { .shipped }

    private struct Researched: Decodable {
        let quote: String?
        let source: String?
        let evidence: String
        let checked: String
    }

    private func research() throws -> [String: Researched] {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/cancel/research.json")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: file.path), "Sources aren't readable from this test run")
        return try JSONDecoder().decode([String: Researched].self, from: Data(contentsOf: file))
    }

    private func guide(_ json: String) throws -> CancelGuide {
        try JSONDecoder().decode(CancelGuide.self, from: Data(json.utf8))
    }

    private func sample(steps: String = #"[{"do":"signIn","on":"calm.com"},{"do":"finish"}]"#, way: String = "online",
                        opens: String = "account", more: String = "") throws -> CancelGuide {
        try guide(#"{"name":"Calm","way":"\#(way)","link":"https://www.calm.com/profile","opens":"\#(opens)","steps":\#(steps),"#
                  + #""source":"https://support.calm.com/hc/1","evidence":"page","checked":"2026-12-23"\#(more)}"#)
    }

    // MARK: Every single one

    func testEveryServiceHasItsOwnGuide() {
        let names = CatalogData.entries.map(\.name) + ServiceDatabase.services.map(\.name)
        let without = names.filter { name in
            guard let guide = book.guide(named: name) else { return true }
            let known = CancelHelp.service(named: name)?.name
            return guide.name != name && guide.name != known && !(CatalogData.otherNames[guide.name] ?? []).contains(name)
        }
        XCTAssertEqual(without, [], "write their guides with the skill pausely-new-service")
        XCTAssertEqual(Set(book.guides.map(\.name)).count, book.guides.count, "one guide per service")
    }

    func testEveryGuideSaysWhatToPressAndWhereItWasRead() {
        for guide in book.guides {
            XCTAssertEqual(guide.link.scheme, "https", guide.name)
            XCTAssertEqual(guide.source.scheme, "https", guide.name)
            XCTAssertNotNil(guide.source.host, guide.name)
            XCTAssertNotNil(guide.checkedDate, guide.name)
            XCTAssertLessThan(guide.checkedDate ?? .distantFuture, Date().addingTimeInterval(86_400), guide.name)
            if [.none, .store].contains(guide.way) {
                XCTAssertEqual(guide.steps, [], guide.name)
            } else {
                XCTAssertGreaterThanOrEqual(guide.steps.count, 2, guide.name)
                XCTAssertLessThanOrEqual(guide.steps.count, 9, guide.name)
            }
            for step in guide.steps {
                XCTAssertEqual(step.action.namesSomething, !(step.target ?? "").isEmpty, "\(guide.name): \(step.action)")
            }
        }
    }

    /// A front page is never called a cancellation page, an account page or instructions.
    private func isFrontPage(_ url: URL) -> Bool { ["", "/"].contains(url.path) && url.fragment == nil }

    func testAFrontPageIsNeverCalledACancellationPage() {
        for guide in book.guides where [.cancel, .account, .help].contains(guide.opens) {
            let isWWWFrontPage = isFrontPage(guide.link) && guide.link.host?.hasPrefix("www.") == true
            XCTAssertFalse(isWWWFrontPage, "\(guide.name): \(guide.link)")
        }
        // A site kept for cancelling alone may have it on its front page (Ligue 1+'s, Paddle's paddle.net):
        // it is then never the address the catalog gives for the service itself.
        for guide in book.guides where guide.opens == .cancel && isFrontPage(guide.link) {
            let site = CatalogData.entries.first { $0.name == guide.name }?.cancellationURL.flatMap(URL.init(string:))?.host
            XCTAssertNotEqual(guide.link.host, site, "\(guide.name): \(guide.link)")
        }
    }

    /// Nothing ships that the research beside the script does not hold, with the company's own words.
    func testEveryGuideRestsOnTheCompanysOwnWords() throws {
        let research = try research()
        for guide in book.guides {
            let found = try XCTUnwrap(research[guide.name], guide.name)
            XCTAssertEqual(found.evidence, guide.evidence.rawValue, guide.name)
            XCTAssertEqual(found.checked, guide.checked, guide.name)
            if guide.way != .none { XCTAssertGreaterThan(found.quote?.count ?? 0, 14, guide.name) }
        }
    }

    // MARK: Whose guide

    func testANameWithItsPlanGetsThatServicesGuideAndALookalikeGetsNone() {
        XCTAssertEqual(book.guide(named: "netflix premium")?.name, "Netflix")
        XCTAssertEqual(book.guide(named: "Spotify Family (yearly)")?.name, "Spotify")
        XCTAssertEqual(book.guide(named: "Brevo Starter")?.name, "Brevo Starter", "a row of its own")
        XCTAssertEqual(book.guide(named: "brevo premium")?.name, "Brevo")
        XCTAssertEqual(book.guide(named: "Reclaim.ai")?.name, "Reclaim.ai")
        XCTAssertEqual(book.guide(named: "쿠팡 와우")?.name, "Coupang Wow")
        for name in ["Netflix Party", "Tom & Ann's Gym #2", "Dropbox Sign Company", ""] {
            XCTAssertNil(book.guide(named: name), name)
        }
    }

    /// A store that bills for it comes first: the service's own page has no button for those.
    func testAStoreThatBillsComesBeforeTheServicesOwnGuide() {
        var spotify = TestFactories.makeSubscription(name: "Spotify")
        XCTAssertEqual(CancelHelp.find(for: spotify).kind, .guide)
        spotify.paymentMethod = "Apple"
        XCTAssertEqual(CancelHelp.find(for: spotify), CancelHelp(kind: .appleSubscription, link: CancelHelp.applesSubscriptions))
    }

    /// An app sold nowhere but in the App Store is cancelled in Settings, by Apple's steps.
    func testAStoreOnlyAppGetsApplesSteps() {
        let apples = CancelHelp(kind: .appleSubscription, link: CancelHelp.applesSubscriptions)
        XCTAssertEqual(CancelHelp.find(for: TestFactories.makeSubscription(name: "Castro Plus")), apples)
        for guide in book.guides where guide.way == .store {
            XCTAssertTrue(guide.stores.contains(.apple), guide.name)
        }
    }

    /// "Where do you pay for it?" is asked only when there is more than one answer: Castro Plus, sold by Apple
    /// alone, was once shown with "To Castro Plus itself" ticked.
    func testWhoBillsIsAskedOnlyWhenThereIsAChoice() throws {
        let castro = try XCTUnwrap(book.guide(named: "Castro Plus"))
        XCTAssertEqual(castro.billers, ["Apple"])
        XCTAssertFalse(castro.asksWhoBills)
        let spotify = try XCTUnwrap(book.guide(named: "Spotify"))
        XCTAssertEqual(spotify.billers, ["Google Play"])
        XCTAssertFalse(spotify.isSoldOnlyInStores)
        XCTAssertTrue(spotify.asksWhoBills)
        XCTAssertFalse(try XCTUnwrap(book.guide(named: "Netflix")).asksWhoBills)
        XCTAssertFalse(try XCTUnwrap(book.guide(named: "iCloud+")).asksWhoBills, "Apple's own, billed by nobody else")
        let music = try XCTUnwrap(book.guide(named: "Apple Music"))
        XCTAssertEqual(music.billers, ["Apple", "Google Play"])
        XCTAssertTrue(music.asksWhoBills, "Apple's own, and started on an Android phone it is Google Play's to cancel")
    }

    /// "Flo" the period tracker was once shown the Korean music service FLO's steps.
    func testCapitalsTellFloFromFLO() {
        XCTAssertEqual(book.guide(named: "Flo")?.name, "Flo Premium")
        // The logo, the category and the site to go back to are the same service's as the steps.
        for (name, service) in ["Flo": "Flo Premium", "flo": "FLO", "FLO": "FLO"] {
            XCTAssertEqual(book.guide(named: name)?.name, service, name)
            XCTAssertEqual(SubscriptionCatalogService.shared.entry(named: name)?.name, service, name)
            XCTAssertEqual(ServiceDomains.domain(for: name), service == "FLO" ? "music-flo.com" : "flo.health", name)
        }
        XCTAssertEqual(book.guide(named: "플로")?.name, "FLO")
    }

    /// The sentence around a name is translated and the name is not, so what a step names is a name, a
    /// number or an address: "Call the number on your membership card" once came out half in English.
    func testAStepNamesAndNeverDescribes() {
        for guide in book.guides {
            for step in guide.steps {
                guard let words = step.target else { continue }
                let described = ["the ", "your ", "its ", "a ", "an "].contains { words.hasPrefix($0) }
                switch step.action {
                case .call: XCTAssertGreaterThanOrEqual(words.filter(\.isNumber).count, 3, "\(guide.name): \(words)")
                case .email: XCTAssertNotNil(words.range(of: #"^[^@\s]+@[^@\s]+\.\w+$"#, options: .regularExpression), "\(guide.name): \(words)")
                case .write: XCTAssertTrue(!described && words.contains(where: \.isNumber), "\(guide.name): \(words)")
                case .pick: XCTFail("\(guide.name): only the stores' steps name what is picked, by the subscription's own name")
                default: XCTAssertFalse(described, "\(guide.name): \(words)")
                }
            }
        }
    }

    /// What Amazon bills is cancelled at Amazon, and only a video service among Prime Video's: NordVPN paid
    /// through Amazon was sent to Prime Video, and in Canada to a page that is not there.
    @MainActor
    func testAmazonSendsVideoAndEverythingElseToTheirOwnPages() {
        func help(_ name: String, _ biller: String) -> CancelHelp {
            CancelHelp.find(for: Subscription(name: name, amount: 5, currency: "USD", billingFrequency: .monthly, paymentMethod: biller))
        }
        for name in ["NordVPN", "Seed", "One Medical", "Ring Protect", "MasterClass"] { XCTAssertEqual(help(name, "Amazon").kind, .amazon, name) }
        for name in ["Paramount+", "Starz", "MLB.TV"] { XCTAssertEqual(help(name, "Amazon").kind, .amazonChannel, name) }
        XCTAssertEqual(help("Anything at all", "Prime Video").kind, .amazonChannel)
        XCTAssertEqual(CancelHelp.amazonLink(video: false, region: "CA")?.absoluteString, "https://www.amazon.ca/yourmembershipsandsubscriptions")
        XCTAssertEqual(CancelHelp.amazonLink(video: true, region: "US")?.absoluteString, "https://www.amazon.com/myac")
        XCTAssertEqual(CancelHelp.amazonLink(video: true, region: "CA")?.absoluteString, "https://www.primevideo.com/settings")
        XCTAssertEqual(CancelHelp.amazonSteps(video: false, name: "NordVPN"),
                       ["Sign in at Amazon.", "Open “Your Memberships & Subscriptions”.", "Choose NordVPN.", "Tap “Manage Subscription”.", "Tap “Cancel Subscription”."])
    }

    /// An icon has no words on it to look for, and "link in the email" is not a button's name.
    func testNoStepQuotesADescriptionAsIfItWereWritten() {
        for guide in book.guides {
            for step in guide.steps where step.action.quotesAButton {
                let words = (step.target ?? "").lowercased()
                for described in [" icon", "avatar", "workspace name", "organization name", "link in ", "link to ", "toggle for", "next to", "inbox", "[", "“", "”"] where words.contains(described) {
                    XCTFail("\(guide.name): \(step.sentence)")
                }
            }
        }
    }

    /// Closing a Backblaze account deletes the backups and a Vultr server is destroyed: 1.1.3's first guides
    /// said so nowhere. A person is told before the first step, and only where it is so.
    func testStepsThatDeleteWhatIsKeptThereSaySoFirst() throws {
        XCTAssertEqual(try sample(more: #","erases":true"#).warning, "This deletes what's in the account for good. Save what you need first.")
        XCTAssertNil(try sample().warning)
        for name in ["Backblaze Personal Backup", "DigitalOcean", "Vultr", "Buzzsprout", "Keeper", "Heroku", "Plivo", "Proposify"] {
            XCTAssertNotNil(try XCTUnwrap(book.guide(named: name)).warning, name)
        }
        for name in ["Netflix", "YouTube Premium", "Spotify"] { XCTAssertNil(try XCTUnwrap(book.guide(named: name)).warning, name) }
    }

    // MARK: Whose country, whose bill

    /// An account at audible.ca is not known at audible.com.
    func testSomeoneElsewhereIsSentToTheirOwnCountrysSite() throws {
        let guide = try guide(#"{"name":"Audible","way":"online","link":"https://www.audible.com/account/overview","opens":"account","#
                              + #""steps":[{"do":"signIn","on":"Audible.com"},{"do":"tap","on":"Cancel membership"}],"region":"US","#
                              + #""sites":{"CA":"www.audible.ca"},"source":"https://help.audible.com/1","evidence":"page","checked":"2026-12-25"}"#)
        let canadian = guide.inCountry("CA")
        XCTAssertEqual(canadian.link.absoluteString, "https://www.audible.ca/account/overview")
        XCTAssertEqual(canadian.steps.first?.sentence, "Sign in at audible.ca.")
        XCTAssertEqual(canadian.steps.last, guide.steps.last)
        XCTAssertEqual(canadian.facts(readerRegion: "CA", locale: Locale(identifier: "en_CA")), [])
        XCTAssertEqual(guide.inCountry("US"), guide)
        // In the book, wherever a country has its own site the first step names it too.
        for guide in book.guides {
            for (country, site) in guide.sites {
                let local = guide.inCountry(country)
                XCTAssertEqual(local.link.host, site, guide.name)
                for step in local.steps where step.action == .signIn {
                    XCTAssertTrue(site.hasSuffix(String((step.target ?? "").split(separator: "/").first ?? "")), "\(guide.name), \(country): \(step.sentence)")
                }
            }
        }
        XCTAssertEqual(guide.inCountry("BR"), guide, "no site known there: the note names the country the steps are for")
        XCTAssertEqual(guide.inCountry("BR").facts(readerRegion: "BR", locale: Locale(identifier: "en_US")), ["Country these steps are for: United States."])
    }

    /// Where only stores bill, the first is shown as chosen, and what is shown is Apple's steps.
    func testAppleIsTheFirstBillerOfWhatOnlyStoresSell() {
        for guide in book.guides where guide.isSoldOnlyInStores {
            XCTAssertEqual(guide.billers.first ?? "Apple", "Apple", guide.name)
        }
    }

    /// Copilot Money's catalog link was Apple's, so its own steps on the web were never shown.
    func testOnlyApplesOwnServicesAndStoreAppsAreSentToApple() {
        for guide in book.guides where guide.isSoldOnlyInStores && guide.way != .store {
            XCTAssertEqual(CancelHelp.service(named: guide.name)?.isBilledByApple ?? guide.link.host?.hasSuffix("apple.com"), true, guide.name)
        }
        XCTAssertEqual(CancelHelp.find(for: TestFactories.makeSubscription(name: "Copilot Money")).kind, .guide)
    }

    func testRokuHasStepsOfItsOwnWhereTheServiceSaysRokuBills() throws {
        let name = try XCTUnwrap(book.guides.first { $0.stores.contains(.roku) && !$0.isSoldOnlyInStores }?.name)
        var sub = TestFactories.makeSubscription(name: name)
        sub.paymentMethod = "Roku"
        XCTAssertEqual(CancelHelp.find(for: sub), CancelHelp(kind: .roku, link: URL(string: "https://my.roku.com/subscriptions")))
        XCTAssertEqual(CancelHelp.rokuSteps(name: "Starz"), ["Sign in at my.roku.com/subscriptions.", "Open “My subscriptions”.", "Choose Starz.", "Tap “Turn off auto-renew”."])
        var other = TestFactories.makeSubscription(name: "Tom & Ann's Channel")
        other.paymentMethod = "Roku"
        XCTAssertEqual(CancelHelp.find(for: other).kind, .roku, "no guide says otherwise")
        for name in ["Disney+", "Hulu", "ESPN+", "Sling TV"] {
            XCTAssertFalse(try XCTUnwrap(book.guide(named: name)).stores.contains(.roku), "\(name): Roku sends people to the service itself")
        }
    }

    /// Amazon's own things with no guide went to a web search; Google Play Pass got letters about cancelling.
    func testAmazonsAndGooglesOwnGoToTheirOwnPages() {
        var kids = TestFactories.makeSubscription(name: "Amazon Kids+")
        kids.paymentMethod = "Amazon"
        XCTAssertEqual(CancelHelp.find(for: kids, region: "CA"), CancelHelp(kind: .amazon, link: URL(string: "https://www.amazon.ca/yourmembershipsandsubscriptions")))
        let pass = TestFactories.makeSubscription(name: "Google Play Pass")
        XCTAssertEqual(CancelHelp.find(for: pass).kind, .googlePlay)
        XCTAssertEqual(CancelHelp.find(for: pass).guide?.name, "Google Play Pass")
        XCTAssertEqual(CancelHelp.resubscribeLink(for: pass)?.url, CancelHelp.googlePlaySubscriptions)
    }

    /// Someone whose service has left the catalog still sees its logo.
    func testAServiceNoLongerListedKeepsItsLogo() {
        for name in ["Marvel Unlimited", "BET+", "Adore Me", "Gitpod", "Delighted", "Jump", "Carvana", "Mem AI", "Rewind AI", "Bloomscape",
                     "Tripadvisor Plus", "Youper Premium", "LoungeBuddy", "LoungeBuddy Access", "Waze Carpool", "Turo All-Star Host",
                     "Rover Sitter Premium", "TaskRabbit Elite", "Hello Dental Insurance", "DayForward Life Insurance", "Audacy Premium"] {
            XCTAssertNil(SubscriptionCatalogService.shared.entry(named: name), name)
            XCTAssertNotNil(ServiceDomains.domain(for: name).flatMap { BundledBrandIcons.shared.image(for: $0) }, name)
        }
    }

    // MARK: In words

    /// Each press has its own sentence, around the button's own words.
    func testEveryKindOfStepReadsAsItsOwnSentence() throws {
        var sentences: Set<String> = []
        for action in CancelGuide.Step.Action.allCases {
            let target = action.namesSomething ? #","on":"Plan & Billing""# : ""
            let step = try JSONDecoder().decode(CancelGuide.Step.self, from: Data(#"{"do":"\#(action.rawValue)"\#(target)}"#.utf8))
            XCTAssertEqual(step.sentence.contains("Plan & Billing"), action.namesSomething, action.rawValue)
            sentences.insert(step.sentence)
        }
        XCTAssertEqual(sentences.count, CancelGuide.Step.Action.allCases.count)
    }

    func testTheButtonSaysWhatItOpens() throws {
        XCTAssertEqual(try sample(opens: "cancel").openLabel, "Open cancellation page")
        XCTAssertEqual(try sample(opens: "account").openLabel, "Open your account page")
        XCTAssertEqual(try sample(opens: "help").openLabel, "Open its cancellation instructions")
        XCTAssertEqual(try sample(opens: "contact").openLabel, "Open its contact page")
        XCTAssertEqual(try sample(opens: "site").openLabel, "Open website")
    }

    func testFactsAreOnlyWhatTheGuideHolds() throws {
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(try sample().facts(readerRegion: "US", locale: english), [])
        let full = try sample(more: #","access":"end","notice":{"count":30,"unit":"day"},"region":"DE""#)
        XCTAssertEqual(full.facts(readerRegion: "US", locale: english),
                       ["Notice needed before it renews: 30 days.", "It keeps working until the end of the time you paid for.",
                        "Country these steps are for: Germany."])
        XCTAssertEqual(full.facts(readerRegion: "DE", locale: english).count, 2)
        let quoting = try sample(steps: #"[{"do":"signIn","on":"calm.com"},{"do":"tap","on":"Cancel plan"}]"#)
        XCTAssertEqual(quoting.facts(readerRegion: "US", locale: english), [])
        XCTAssertEqual(quoting.facts(readerRegion: "DE", locale: Locale(identifier: "de_DE")).count, 1, "whose language the buttons are in")
        let japanese = try sample(steps: #"[{"do":"signIn","on":"abema.tv"},{"do":"tap","on":"解約する"}]"#, more: #","region":"JP""#)
        XCTAssertEqual(japanese.facts(readerRegion: "JP", locale: Locale(identifier: "ja_JP")), [], "the buttons are in the reader's language")
        XCTAssertEqual(CancelGuide.length(try XCTUnwrap(full.notice), locale: Locale(identifier: "de_DE")), "30 Tage")
    }

    /// Read off the buttons themselves, as a guide doesn't always name a country, nor a country's apps its language.
    func testWhatLanguageTheButtonsAreIn() throws {
        func written(_ name: String, _ language: String) throws -> Bool {
            try XCTUnwrap(CancelGuideBook.shipped.guide(named: name)).buttonsAreWritten(in: language)
        }
        XCTAssertTrue(try written("Melon", "ko"))
        XCTAssertFalse(try written("Netflix", "ko"))
        XCTAssertTrue(try written("U-NEXT", "ja"))
        XCTAssertFalse(try written("Melon", "ja"))
        XCTAssertFalse(try written("Careem Plus", "ar"), "English buttons in an Emirati app")
        XCTAssertTrue(try written("Joyn PLUS+", "de"))
        XCTAssertFalse(try written("Netflix", "de"))
    }

    func testTheProofNamesThePageAndTheDay() throws {
        let read = try XCTUnwrap(PriceBook.day("2026-12-24"))
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(try sample().proof(locale: english, now: read), "From support.calm.com, checked Dec 23.")
        // Only a page that was read is called checked.
        func evidence(_ kind: String) throws -> CancelGuide {
            try guide(#"{"name":"Calm","way":"email","link":"https://www.calm.com/contact","opens":"contact","steps":[{"do":"email","on":"help@calm.com"},{"do":"ask"}],"#
                      + #""source":"https://support.calm.com/hc/1","evidence":"\#(kind)","checked":"2026-12-23"}"#)
        }
        XCTAssertEqual(try evidence("search").proof(locale: english, now: read), "From a web search about support.calm.com, Dec 23. Its page may differ.")
        XCTAssertNil(try evidence("contact").proof(locale: english, now: read))
        XCTAssertEqual(try evidence("contact").facts(readerRegion: "US", locale: english),
                       ["Pausely couldn't find how to cancel on its site. This is its own support contact."])
    }

    /// Nothing to cancel: the button promises no page about cancelling.
    func testAServiceThatNeverChargesAgainOpensItsWebsite() throws {
        XCTAssertEqual(try sample(steps: "[]", way: "none", opens: "help").openLabel, "Open website")
    }

    func testACallIsDialledAndAnAddressIsWrittenTo() throws {
        let call = try sample(steps: #"[{"do":"call","on":"1-888-649-2716"},{"do":"ask"}]"#, way: "phone")
        XCTAssertEqual(call.phoneLink?.absoluteString, "tel:18886492716")
        XCTAssertNil(try sample(steps: #"[{"do":"call","on":"1-888-649-2716"},{"do":"ask"}]"#).phoneLink, "only when calling is the way")
        XCTAssertNil(try sample(steps: #"[{"do":"call","on":"*111"},{"do":"ask"}]"#, way: "phone").phoneLink, "111 without its star is another number")
        XCTAssertEqual(try sample(steps: #"[{"do":"email","on":"help@calm.com"},{"do":"ask"}]"#, way: "email").emailAddress, "help@calm.com")
    }
}
