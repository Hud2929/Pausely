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
        XCTAssertFalse(try XCTUnwrap(book.guide(named: "Apple Music")).asksWhoBills, "Apple's own")
    }

    /// "Flo" the period tracker was once shown the Korean music service FLO's steps.
    func testCapitalsTellFloFromFLO() {
        XCTAssertEqual(book.guide(named: "Flo")?.name, "Flo Premium")
        XCTAssertEqual(book.guide(named: "flo")?.name, "Flo Premium")
        XCTAssertEqual(book.guide(named: "FLO")?.name, "FLO")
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
                case .pick: break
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

    /// An icon has no words on it to look for.
    func testNoStepQuotesAnIconAsIfItWereWritten() {
        for guide in book.guides {
            for step in guide.steps where step.target?.lowercased().contains("pencil icon") == true { XCTFail("\(guide.name): \(step.sentence)") }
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
        XCTAssertEqual(CancelGuide.length(try XCTUnwrap(full.notice), locale: Locale(identifier: "de_DE")), "30 Tage")
    }

    func testTheProofNamesThePageAndTheDay() throws {
        let read = try XCTUnwrap(PriceBook.day("2026-12-24"))
        XCTAssertEqual(try sample().proof(locale: Locale(identifier: "en_US"), now: read), "From support.calm.com, checked Dec 23.")
    }

    func testACallIsDialledAndAnAddressIsWrittenTo() throws {
        let call = try sample(steps: #"[{"do":"call","on":"1-888-649-2716"},{"do":"ask"}]"#, way: "phone")
        XCTAssertEqual(call.phoneLink?.absoluteString, "tel:18886492716")
        XCTAssertNil(try sample(steps: #"[{"do":"call","on":"1-888-649-2716"},{"do":"ask"}]"#).phoneLink, "only when calling is the way")
        XCTAssertEqual(try sample(steps: #"[{"do":"email","on":"help@calm.com"},{"do":"ask"}]"#, way: "email").emailAddress, "help@calm.com")
    }
}
