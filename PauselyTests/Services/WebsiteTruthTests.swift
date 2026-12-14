import XCTest
@testable import Pausely

/// The website (`pausely.pro/`) and the one email the website causes say what the app does. The
/// policy pages are the ones the app links to, so a wrong sentence there is the app's wrong sentence.
/// Found on 2026-11-12: the privacy policy described reading Screen Time and collecting crash logs
/// (the app does neither), put the data in "your region" (it is in the United States), offered an
/// export in a format the app doesn't make, and sent deletion requests to another domain; the terms
/// set two minimum ages and sold "deep savings analysis and cheaper alternatives"; the welcome email
/// promised early access, analytics and perks, and no way to leave the list.
final class WebsiteTruthTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// What a visitor reads: the page without its markup, styles and scripts.
    private func text(of page: String) throws -> String {
        let url = root.appendingPathComponent("pausely.pro").appendingPathComponent(page)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "Sources aren't readable from this test run")
        var html = try String(contentsOf: url, encoding: .utf8)
        for block in ["<script[\\s\\S]*?</script>", "<style[\\s\\S]*?</style>", "<[^>]+>"] {
            html = html.replacingOccurrences(of: block, with: " ", options: .regularExpression)
        }
        return html.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private func welcomeEmail() throws -> String {
        let url = root.appendingPathComponent("supabase/functions/waitlist-signup/index.ts")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "Sources aren't readable from this test run")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private let pages = ["index.html", "privacy.html", "terms.html", "refunds.html", "cookies.html",
                         "support.html", "delete.html", "waitlist.html"]

    private func source(of file: String) throws -> String {
        let url = root.appendingPathComponent("pausely.pro").appendingPathComponent(file)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "Sources aren't readable from this test run")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func matches(_ pattern: String, in text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    /// Found 2026-12-13: the home page never linked to the App Store, and no page had a description, a
    /// canonical address, a sitemap entry or a card for when it is shared. Every page now says what it is,
    /// in one place, and the home page points at the app the store sells.
    func testEveryPageCanBeFoundAndTheHomePageLeadsToTheApp() throws {
        let sitemap = matches(#"<loc>([^<]+)</loc>"#, in: try source(of: "sitemap.xml"))
        XCTAssertTrue(try source(of: "robots.txt").contains("Sitemap: https://pausely.pro/sitemap.xml"))
        var canonicals: [String] = []
        for page in pages {
            let html = try source(of: page)
            let descriptions = matches(#"<meta name="description" content="([^"]+)">"#, in: html)
            XCTAssertEqual(descriptions.count, 1, page)
            XCTAssertTrue((50...200).contains(descriptions.first?.count ?? 0), "\(page): a description search engines show whole")
            let canonical = matches(#"<link rel="canonical" href="([^"]+)">"#, in: html)
            XCTAssertEqual(canonical.count, 1, page)
            canonicals += canonical
        }
        XCTAssertEqual(Set(canonicals), Set(sitemap), "the sitemap lists every page, at its canonical address")
        XCTAssertEqual(canonicals.count, Set(canonicals).count, "no two pages claim one address")

        let appID = try XCTUnwrap(matches(#"/id(\d+)"#, in: AppConfig.writeReviewURL).first)
        let home = try source(of: "index.html")
        XCTAssertTrue(home.contains(#"<meta name="apple-itunes-app" content="app-id=\#(appID)">"#), "Safari's banner opens this app")
        XCTAssertTrue(home.contains(#"<a class="store" href="https://apps.apple.com/app/id\#(appID)">"#))
        XCTAssertTrue(try text(of: "index.html").contains("Free to download, with an optional Pausely Pro subscription."))

        let block = try XCTUnwrap(matches(#"<script type="application/ld\+json">([\s\S]*?)</script>"#, in: home).first)
        let app = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(block.utf8)) as? [String: Any])
        XCTAssertEqual(app["@type"] as? String, "MobileApplication")
        XCTAssertEqual(app["applicationCategory"] as? String, "FinanceApplication", "the store's category is Finance")
        XCTAssertEqual(app["downloadUrl"] as? String, "https://apps.apple.com/app/id\(appID)")
        XCTAssertNil(app["aggregateRating"], "no rating the store has not shown")
    }

    func testNoPageOffersWhatTheAppDoesNotDo() throws {
        let neverSaid = ["early access", "advanced analytics", "advanced subscription analytics", "perks", "cheaper alternatives",
                         "savings analysis", "spending analysis", "smart subscription", "screen time api", "crash logs",
                         "referral", "renewal verdict", "session duration", "(json)", "tls 1.3", "your region",
                         "import from gmail", "pausely.app"]
        for page in pages {
            let said = try text(of: page).lowercased()
            XCTAssertEqual(neverSaid.filter { said.contains($0) }, [], page)
        }
        let email = try welcomeEmail().lowercased()
        XCTAssertEqual(neverSaid.filter { email.contains($0) }, [], "the welcome email")
    }

    func testTheTermsAndThePolicyGiveTheAppsOwnFigures() throws {
        let terms = try text(of: "terms.html")
        let privacy = try text(of: "privacy.html")

        let age = AgeConsentManager.minimumAge
        XCTAssertTrue(terms.contains("at least \(age) years of age"), "the terms' minimum age")
        XCTAssertTrue(terms.contains("aged \(age) and over"))
        XCTAssertTrue(privacy.contains("aged \(age) and over"))
        XCTAssertNil(terms.range(of: #"at least (?!16)\d+ years"#, options: .regularExpression), "one minimum age, not two")

        XCTAssertTrue(terms.contains("Track up to \(FreeTier.subscriptionLimit) subscriptions"))
        XCTAssertTrue(terms.contains("\(FreeTier.screenshotImportLimit) free screenshot import"))
        XCTAssertEqual(ProFeature.allCases, [.unlimitedSubscriptions, .pausePlan, .spendForecast, .batchScreenshotImport, .cancelConcierge])
        XCTAssertTrue(terms.contains("Tracks all of your subscriptions, adds Pause Plan, 12-month spend forecast, unlimited screenshot imports (up to 10 at once), and pre-drafted cancellation and refund emails"))
    }

    /// Everyone the app or the website sends anything to is named in the policy.
    func testThePolicyNamesEveryoneTheAppTalksTo() throws {
        let privacy = try text(of: "privacy.html")
        let rates = try XCTUnwrap(URL(string: AppConfig.exchangeRatesURL)?.host)
        XCTAssertEqual(rates, "api.exchangerate-api.com")
        for processor in ["Supabase", "Apple", "Google", "ExchangeRate-API", "Resend", "Each service's own website",
                          // Found 11-17: the support mailbox, the website's host and the one logo served
                          // from a content host were not named.
                          "Proton AG", "GitHub", "Amazon CloudFront"] {
            XCTAssertTrue(privacy.contains(processor), "\(processor) is missing from the policy")
        }
        XCTAssertTrue(AppConfig.supportEmail.hasSuffix("@proton.me"), "the mailbox the policy names Proton for")
    }

    /// Found 11-17: the policy said reminders were kept only on the device, while each subscription's
    /// reminder lead time goes to the account with it; and it offered an unsubscribe link no email has.
    func testThePolicySaysWhatGoesToTheAccountWithEachSubscription() throws {
        let privacy = try text(of: "privacy.html")
        let sent = Set(Mirror(reflecting: SubscriptionRecord(from: TestFactories.makeSubscription())).children.compactMap(\.label))
        XCTAssertTrue(sent.contains("notify_before_days"))
        XCTAssertTrue(privacy.contains("how many days ahead you want to be reminded about it"))
        XCTAssertTrue(sent.contains("trial_ends_at") && sent.contains("status") && sent.contains("currency"))
        XCTAssertTrue(privacy.contains("its status (for example active, in a free trial, or cancelled), when its free trial ends"))
        XCTAssertFalse(privacy.contains("unsubscribe link"))
        XCTAssertFalse(privacy.contains("your reminders are stored only on your device"))
    }

    /// What the policy says about the app's data is what the code does.
    func testThePolicyDescribesWhatTheAppKeepsAndWhere() throws {
        let privacy = try text(of: "privacy.html")
        XCTAssertTrue(privacy.contains("Pausely does not read Screen Time. The hours you enter stay on your device."))
        XCTAssertTrue(LocalUserData.personalKeyPrefixes.contains("usage_"), "hours of use are kept on the device and wiped with it")
        XCTAssertTrue(privacy.contains("no analytics, advertising or crash-reporting software"))
        // The copies the policy promises are the ones the export screen makes.
        XCTAssertEqual(ExportFormat.allCases.map(\.rawValue), ["CSV", "PDF", "JSON", "Calendar"])
        XCTAssertTrue(privacy.contains("a CSV spreadsheet, or a JSON file with your list and its history; both from Profile → Export your list, which can also make a PDF to print and a calendar file of your renewals"))
        XCTAssertTrue(privacy.contains("Profile → Privacy & security → Delete account"))
        XCTAssertTrue(try text(of: "delete.html").contains("Profile → Privacy & security → Delete account"))
        XCTAssertFalse(privacy.contains("not yet switched on in the App Store version"), "email import is in the release build")
        XCTAssertTrue(privacy.contains("The app password is kept in this device's Keychain (this device only) and is sent only to your own email provider."))
        XCTAssertTrue(privacy.contains("Microsoft's sign-in tokens are kept in this device's Keychain (this device only) and are sent only to Microsoft."))
        XCTAssertTrue(privacy.contains("Sign in with Google is not yet in the App Store version of Pausely."), "Google's sign-in is off in release builds")
        // Google's Limited Use: what came through the Gmail API is marked (`GoogleUserData`) and the server's
        // comparison leaves it out (APPLY Part 5, `NOT s.google_user_data`). The policy says so, and never the opposite.
        XCTAssertTrue(privacy.contains("A subscription found in your mail through Sign in with Google is never counted in these totals."))
        XCTAssertTrue(privacy.contains("Google user data is never combined with other people's data."))
        XCTAssertFalse(privacy.contains("its monthly amount is then counted in the anonymous totals"))
        let apply = try String(contentsOf: root.appendingPathComponent("supabase/APPLY_2026-12-06.sql"), encoding: .utf8)
        XCTAssertTrue(apply.contains("AND NOT s.google_user_data"), "the policy promises what the server's comparison does")
    }

    /// While a release build has Insights' "Compared with others" (`FeatureFlags`, read from its source as
    /// `StoreListingTests` reads it), the policy says what is combined, how often, what comes out, when the app
    /// shows it and where the comparison happens, with the figures the server's function and the app keep to.
    func testThePolicyDescribesTheSpendingComparisonWhileTheAppHasIt() throws {
        let flags = try String(contentsOf: root.appendingPathComponent("Pausely/Core/FeatureFlags.swift"), encoding: .utf8)
        guard flags.contains("static let spendBenchmarkEnabled = true") else { return }
        let privacy = try text(of: "privacy.html")
        XCTAssertTrue(privacy.contains("Comparing your spending with others"), "section 2 has the comparison")
        XCTAssertTrue(privacy.contains("When you keep your list in a Pausely account, its monthly amounts are combined at most once a day with other accounts' into anonymous totals (nine rounded monthly figures and a count of people rounded down to ten, with no account named or shown on its own)."))
        XCTAssertTrue(privacy.contains("The app shows a comparison only once at least \(SpendBenchmark.fewestPeople) accounts qualify, and compares those totals with your own on your device, without sending your total to us."))
        XCTAssertTrue(privacy.contains("into anonymous totals that the app compares with your own spending on your device"), "what it is used for")
        XCTAssertTrue(privacy.contains("anonymous combined spending figures (no account named)"), "who holds it: Supabase's row")

        // The figures are the function's: once a day, nine cut-offs, at least 50 people counted in tens.
        let sql = try String(contentsOf: root.appendingPathComponent("supabase/migrations/20261206_spend_benchmark.sql"), encoding: .utf8)
        for rule in ["interval '24 hours'", "cardinality(cuts) = 9", "v_count >= \(SpendBenchmark.fewestPeople)", "v_count / 10 * 10"] {
            XCTAssertTrue(sql.contains(rule), "the policy's figure is no longer the function's: \(rule)")
        }
        // "Without sending your total to us": the question carries the public key alone and an empty body.
        let request = SpendBenchmarkService.request(project: URL(string: "https://example.supabase.co")!, publicKey: "public")
        XCTAssertEqual(request.httpBody, Data("{}".utf8))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer public", "no account's token")
    }

    /// The owner's rule since 2026-12-07: a material change is told on or before the day it takes effect; no
    /// notice period is promised (the pages promised 14 days until then).
    func testChangesAreToldOnOrBeforeTheDay() throws {
        let sentence = "We will tell you about material changes in the app or by email on or before the day they take effect."
        XCTAssertTrue(try text(of: "privacy.html").contains(sentence))
        XCTAssertTrue(try text(of: "terms.html").contains(sentence))
        for page in pages {
            let said = try text(of: page).lowercased()
            for promise in ["days before taking effect", "days before the change takes effect", "days' notice", "days notice"] {
                XCTAssertFalse(said.contains(promise), "\(page) still promises a notice period: \(promise)")
            }
        }
    }

    func testEveryPageGivesOneAddressAndOneAnswerTime() throws {
        for page in ["privacy.html", "terms.html", "refunds.html", "cookies.html", "support.html"] {
            XCTAssertTrue(try text(of: page).contains(AppConfig.supportEmail) || page == "support.html", page)
        }
        XCTAssertTrue(try text(of: "support.html").contains("within 48 hours"))
        XCTAssertTrue(try text(of: "terms.html").contains("Within 48 hours"))
        XCTAssertFalse(try text(of: "support.html").contains("24 hours"))
    }

    /// The welcome email promises one email and a way out; the way out has to reach someone.
    func testTheWelcomeEmailKeepsItsWord() throws {
        let email = try welcomeEmail()
        XCTAssertTrue(email.contains("To leave the list, reply to this email or write to pausely@proton.me"))
        XCTAssertTrue(email.contains("reply_to: 'pausely@proton.me'"), "a reply must reach a mailbox someone reads")
        XCTAssertTrue(try text(of: "waitlist.html").contains("To leave the list, reply to the email we send you or write to pausely@proton.me."))
    }
}
