import XCTest
@testable import Pausely

/// The App Store listing (`metadata/`) says only what the app keeps. Its numbers are counted from the
/// code, its names are the app's own in each language, every language says the same things, and
/// nothing the release build hides is offered. The listing used to promise "1,000+ services with
/// their plans and prices" (848, and no prices), "900+ cancel links" (522 real pages), a weekly
/// total, "savings analysis" in Pro, and a generator script that would have put "cheaper
/// alternatives" back.
final class StoreListingTests: XCTestCase {

    private struct Listing {
        let locale: String
        let name: String, subtitle: String, keywords: String, promo: String, description: String, whatsNew: String
        var language: String { String(locale.prefix(2)) }
    }

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func listings() throws -> [Listing] {
        let info = root.appendingPathComponent("metadata/app-info")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: info.path), "Sources aren't readable from this test run")
        let versions = root.appendingPathComponent("metadata/version")
        let newest = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: versions.path)
            .filter { !$0.hasPrefix(".") }
            .max { $0.compare($1, options: .numeric) == .orderedAscending })
        func fields(_ url: URL) throws -> [String: String] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: String])
        }
        return try FileManager.default.contentsOfDirectory(atPath: info.path).filter { $0.hasSuffix(".json") }.sorted().map { file in
            let app = try fields(info.appendingPathComponent(file))
            let version = try fields(versions.appendingPathComponent(newest).appendingPathComponent(file))
            return Listing(locale: String(file.dropLast(5)),
                           name: app["name"] ?? "", subtitle: app["subtitle"] ?? "",
                           keywords: version["keywords"] ?? "", promo: version["promotionalText"] ?? "",
                           description: version["description"] ?? "", whatsNew: version["whatsNew"] ?? "")
        }
    }

    private func english() throws -> Listing {
        try XCTUnwrap(try listings().first { $0.locale == "en-US" })
    }

    private func number(_ pattern: String, in text: String) throws -> Int {
        let match = try XCTUnwrap(text.range(of: pattern, options: .regularExpression), "the listing no longer says \(pattern)")
        return try XCTUnwrap(Int(text[match].filter(\.isNumber)))
    }

    private func numbers(in text: String) -> Set<Int> {
        var found: Set<Int> = []
        var digits = ""
        for character in text + " " {
            if character.isASCII, character.isNumber { digits.append(character) } else if !digits.isEmpty {
                if let value = Int(digits) { found.insert(value) }
                digits = ""
            }
        }
        return found
    }

    // MARK: - Limits

    func testEveryFieldFitsTheStoresLimits() throws {
        let all = try listings()
        XCTAssertEqual(all.map(\.locale), ["ar-SA", "de-DE", "en-AU", "en-CA", "en-GB", "en-US", "es-ES", "es-MX", "fr-CA", "fr-FR", "ja"])
        for listing in all {
            XCTAssertLessThanOrEqual(listing.name.count, 30, "\(listing.locale) name")
            XCTAssertLessThanOrEqual(listing.subtitle.count, 30, "\(listing.locale) subtitle")
            XCTAssertLessThanOrEqual(listing.keywords.count, 100, "\(listing.locale) keywords")
            XCTAssertLessThanOrEqual(listing.promo.count, 170, "\(listing.locale) promotional text")
            XCTAssertLessThanOrEqual(listing.description.count, 4000, "\(listing.locale) description")
            XCTAssertLessThanOrEqual(listing.whatsNew.count, 4000, "\(listing.locale) what's new")
            XCTAssertFalse(listing.description.isEmpty || listing.whatsNew.isEmpty || listing.promo.isEmpty, listing.locale)
        }
    }

    /// A keyword is spent once: not repeated, and not a word the name or subtitle already holds.
    func testKeywordsAreNotWasted() throws {
        for listing in try listings() {
            let keywords = listing.keywords.components(separatedBy: ",")
            XCTAssertFalse(listing.keywords.contains(" "), "\(listing.locale): a space after a comma counts against the limit")
            XCTAssertEqual(Set(keywords).count, keywords.count, "\(listing.locale) repeats a keyword")
            let title = Set((listing.name + " " + listing.subtitle).lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            XCTAssertEqual(keywords.filter { title.contains($0.lowercased()) }, [], "\(listing.locale) repeats its name or subtitle")
        }
    }

    // MARK: - Truth

    func testTheNumbersAreCountedFromTheApp() throws {
        let text = try english().description

        let services = try number(#"\d+\+ popular services"#, in: text)
        XCTAssertLessThanOrEqual(services, CatalogData.entries.count)
        XCTAssertGreaterThan(services + 100, CatalogData.entries.count, "the catalog has grown past what the listing says")

        // A page on the service's own site where it is cancelled; a link to a front page is not one.
        func isAPage(_ address: String?) -> Bool {
            guard let address, let url = URL(string: address) else { return false }
            return !CancelHelp.isFrontPage(url)
        }
        let pages = Set(ServiceDatabase.services.filter { isAPage($0.cancelURL) }.map { $0.name.lowercased() })
            .union(CatalogData.entries.filter { isAPage($0.cancellationURL) }.map { $0.name.lowercased() })
        XCTAssertLessThanOrEqual(try number(#"cancellation page of \d+\+ services"#, in: text), pages.count)

        XCTAssertEqual(try number(#"\d+ currencies"#, in: text), CurrencyManager.shared.allCurrencies.count)
        XCTAssertFalse(text.contains("130+ currencies"), "exact currency count (130), not 130+")
        XCTAssertEqual(try number(#"up to \d+ subscriptions for free"#, in: text), FreeTier.subscriptionLimit)
        XCTAssertEqual(try number(#"\d+ free screenshot import"#, in: text), FreeTier.screenshotImportLimit)
        XCTAssertEqual(SubscriptionEditDraft.reminderOptions.filter { $0 > 0 }, [1, 3, 7], "the listing says 1, 3 or 7 days before")

        // Every language gives the same figures.
        let figures = numbers(in: text)
        for listing in try listings() {
            XCTAssertEqual(numbers(in: listing.description), figures, listing.locale)
        }
    }

    /// Pro is exactly what `ProFeature` unlocks, and the listing names nothing else as paid.
    func testProIsWhatTheAppUnlocks() throws {
        XCTAssertEqual(ProFeature.allCases, [.unlimitedSubscriptions, .pausePlan, .spendForecast, .batchScreenshotImport, .cancelConcierge])
        XCTAssertTrue(try english().description.contains("Pausely Pro tracks all of them and adds Pause Plan, 12-month forecast and cut simulator, unlimited screenshot imports (up to 10 at once), and cancellation and refund email drafts."))
        // The repository's front page says the same. It used to add "the full savings analysis".
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains("Pausely Pro: unlimited subscriptions, Pause Plan, 12-month forecast & cut simulator, unlimited screenshot\nimports (up to 10 at once), and cancellation & refund email drafts."))
    }

    /// What a release build switches on (`FeatureFlags`), read from its source: a debug test run has every
    /// switch on, so the values in memory say nothing about release.
    private func shipsInRelease(_ flag: String) throws -> Bool {
        let flags = try String(contentsOf: root.appendingPathComponent("Pausely/Core/FeatureFlags.swift"), encoding: .utf8)
        return flags.contains("static let \(flag) = true")
    }

    func testNothingTheAppCannotKeepIsOffered() throws {
        // Never in the app, or gone from it. "bank" and "scan" promise a reading the importer can't vouch for.
        var neverSaid = ["receipts from", "scan", "wrapped", "renewal verdict", "dashboard", "weekly",
                         "plans and prices", "savings analysis", "cheaper", "alternative", "in one tap", "one tap",
                         "automatically cancel", "ai-powered", "bank", "face id", "instant"]
        // Email import is named only while a release build has it: by app password (Gmail, iCloud, Yahoo,
        // AOL, any IMAP inbox) and with Microsoft's own sign-in (Outlook, Hotmail).
        if try !shipsInRelease("imapImportEnabled") { neverSaid += ["inbox", "gmail", "icloud mail", "yahoo", "aol", "imap", "app password"] }
        if try !shipsInRelease("microsoftImportEnabled") { neverSaid += ["outlook", "hotmail", "microsoft"] }
        for listing in try listings() where listing.language == "en" {
            let said = [listing.description, listing.whatsNew, listing.promo, listing.subtitle].joined(separator: "\n").lowercased()
            XCTAssertEqual(neverSaid.filter { said.contains($0) }, [], listing.locale)
            // An import is never said to happen by itself: the person picks, checks and ticks.
            for line in said.components(separatedBy: "\n") where line.contains("import") {
                XCTAssertFalse(line.contains("automatic"), "\(listing.locale): \(line)")
            }
        }
        // "bank" and "scan" in every language of the listing.
        let alsoNever: [String: [String]] = ["de": ["bank", "scann"], "es": ["banco", "bancari", "escane"],
                                             "fr": ["banque", "bancaire", "scann"], "ja": ["銀行", "スキャン"], "ar": ["بنك", "مصرف", "مسح ضوئي"]]
        for listing in try listings() {
            let said = [listing.description, listing.whatsNew, listing.promo].joined(separator: "\n").lowercased()
            XCTAssertEqual((alsoNever[listing.language] ?? []).filter { said.contains($0) }, [], listing.locale)
        }
        // A search term the app cannot answer is a promise too: "find", "hidden", "cheaper" in six languages.
        let neverSearched: Set = ["find", "hidden", "cheaper", "alternative", "cache", "trouver", "versteckt", "خفية", "escondido", "oculto"]
        for listing in try listings() {
            XCTAssertEqual(listing.keywords.components(separatedBy: ",").filter { neverSearched.contains($0) }, [], listing.locale)
        }
    }

    /// Where the listing names an inbox, it says how that inbox connects, as the release build does: Gmail
    /// and the others by an app password made in the account's own settings, Outlook and Hotmail with
    /// Microsoft's own sign-in.
    func testEmailImportIsDescribedAsItShips() throws {
        for listing in try listings() where listing.language == "en" {
            for text in [listing.description, listing.whatsNew] {
                let said = text.lowercased()
                if said.contains("gmail") {
                    XCTAssertTrue(try shipsInRelease("imapImportEnabled"), listing.locale)
                    XCTAssertTrue(said.contains("app password"), "\(listing.locale): Gmail without how it connects")
                }
                if said.contains("outlook") || said.contains("hotmail") {
                    XCTAssertTrue(try shipsInRelease("microsoftImportEnabled"), listing.locale)
                    XCTAssertTrue(said.contains("microsoft's own sign-in"), "\(listing.locale): Outlook without how it connects")
                }
            }
        }
        XCTAssertTrue(try english().description.contains("Import from email:"), "the listing describes email import")
        XCTAssertTrue(try english().description.contains("Import from screenshots:"), "and screenshot import")
    }

    /// Google's own sign-in waits for Google's approval: while a release build hasn't it, no language of
    /// the listing says it, in the app's own words for it.
    /// The iPad's pictures say iPad: the frame script swaps the caption's iPhone for iPad on that device and
    /// stops if one would still say iPhone there.
    func testTheIPadsPicturesSayIPad() throws {
        let script = try String(contentsOf: root.appendingPathComponent("scripts/store_frames.swift"), encoding: .utf8)
        XCTAssertTrue(script.contains("let onIPad = layout.name == \"ipad-13\""))
        XCTAssertTrue(script.contains("replacingOccurrences(of: \"iPhone\", with: \"iPad\")"))
        XCTAssertTrue(script.contains("says iPhone on the iPad"))
        XCTAssertTrue(try captionPlan().captions.values.contains { $0.values.contains { $0.headline.contains("iPhone") } },
                      "a caption names the device, so the swap matters")
    }

    /// The listing says what the app says about mail: it never leaves the iPhone. Nothing about servers,
    /// where subscriptions someone adds do go.
    func testTheListingMakesNoClaimAboutServers() throws {
        for listing in try listings() {
            let said = [listing.description, listing.promo, listing.whatsNew].joined(separator: "\n")
            for word in ["server", "serveur", "servidor", "Server", "サーバー", "خادم", "خوادم"] {
                XCTAssertFalse(said.localizedCaseInsensitiveContains(word), "\(listing.locale) speaks of \(word)")
            }
        }
    }

    func testTheListingNeverOffersGoogleSignInWhileItIsOff() throws {
        let flags = try String(contentsOf: root.appendingPathComponent("Pausely/Core/FeatureFlags.swift"), encoding: .utf8)
        try XCTSkipIf(!flags.contains("static let gmailImportEnabled = onInDebugBuilds"), "Google's sign-in ships: this no longer applies")
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(contentsOf: root.appendingPathComponent("Pausely/Localizable.xcstrings"))) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        let entry = try XCTUnwrap(strings["Sign in with Google"]?["localizations"] as? [String: Any])
        for listing in try listings() {
            var words = ["sign in with google", "google sign-in", "google's sign-in"]
            if let unit = (entry[listing.language] as? [String: Any])?["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                words.append(value.lowercased())
            }
            let said = [listing.description, listing.whatsNew, listing.promo, listing.subtitle].joined(separator: "\n").lowercased()
            XCTAssertEqual(words.filter { said.contains($0) }, [], listing.locale)
        }
    }

    /// Apple's guideline 2.3.7: no other company's name in the keywords.
    func testKeywordsNameNoOtherCompany() throws {
        let names = ["gmail", "google", "outlook", "hotmail", "microsoft", "yahoo", "icloud", "aol", "apple", "netflix", "spotify"]
        for listing in try listings() {
            let keywords = listing.keywords.lowercased().components(separatedBy: ",")
            XCTAssertEqual(keywords.filter { word in names.contains { word.contains($0) } }, [], listing.locale)
        }
    }

    // MARK: - One voice

    /// What the listing calls a thing is what the app calls it, in each language.
    func testTheListingUsesTheAppsOwnNames() throws {
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(contentsOf: root.appendingPathComponent("Pausely/Localizable.xcstrings"))) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        func name(_ key: String, in language: String) -> String? {
            guard language != "en" else { return key }
            let unit = ((strings[key]?["localizations"] as? [String: Any])?[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
        for listing in try listings() {
            for key in ["Savings Receipt", "Pause Plan", "Your year in subscriptions"] {
                let appsName = try XCTUnwrap(name(key, in: listing.language), "\(key) in \(listing.language)")
                XCTAssertNotNil(listing.description.range(of: appsName, options: .caseInsensitive),
                                "\(listing.locale) doesn't call \(key) \"\(appsName)\"")
            }
        }
    }

    func testEveryLanguageSaysTheSameThings() throws {
        let master = try english()
        func bullets(_ text: String) -> Int { text.components(separatedBy: "•").count - 1 }
        for listing in try listings() {
            XCTAssertEqual(bullets(listing.description), bullets(master.description), "\(listing.locale) description")
            XCTAssertEqual(bullets(listing.whatsNew), bullets(master.whatsNew), "\(listing.locale) what's new")
            XCTAssertEqual(listing.description.components(separatedBy: "\n\n").count,
                           master.description.components(separatedBy: "\n\n").count, "\(listing.locale) sections")
            for link in ["https://pausely.pro/terms.html", "https://pausely.pro/privacy.html", "pausely@proton.me"] {
                XCTAssertTrue(listing.description.contains(link), "\(listing.locale) is missing \(link)")
            }
        }
    }

    /// The ten pictures on the listing are captures of a debug build, which has what the
    /// release build has not: Google's own sign-in to an inbox. A capture run (`--screenshots`)
    /// switches it off, so no picture shows a way in that a customer will not find; email by app
    /// password and Microsoft's sign-in are in the release build, and so may be in a picture. The tour's
    /// capture test takes every picture in such a run, of one list. (The pictures in the
    /// repository until 2026-11-17 were of the design before this one.)
    func testAPictureForTheStoreShowsOnlyWhatTheReleaseBuildShows() throws {
        // Unit tests are not a capture run: in a debug build the features are there to be tested.
        #if DEBUG
        XCTAssertFalse(LaunchFlag.screenshots.isSet)
        XCTAssertTrue(FeatureFlags.inboxImportEnabled)
        #endif
        let flags = try String(contentsOf: root.appendingPathComponent("Pausely/Core/FeatureFlags.swift"), encoding: .utf8)
        XCTAssertTrue(flags.contains("#if DEBUG\n        return !LaunchFlag.screenshots.isSet && !LaunchFlag.isSet(\"--release-flags\")\n        #else\n        return false\n        #endif"))
        XCTAssertTrue(flags.contains("static let gmailImportEnabled = onInDebugBuilds"), "Google's sign-in waits for Google")
        XCTAssertTrue(flags.contains("static let microsoftImportEnabled = true"), "Microsoft's sign-in ships")
        XCTAssertTrue(flags.contains("static let imapImportEnabled = true"), "email by app password ships")
        let tour = try String(contentsOf: root.appendingPathComponent("PauselyUITests/ScreenTourTests.swift"), encoding: .utf8)
        let capture = try XCTUnwrap(tour.range(of: "func testStoreScreenshots() throws {"))
        let body = String(tour[capture.upperBound...].prefix(2200))
        XCTAssertTrue(body.contains("[\"--uitesting\", \"--demo-mode\", \"--screenshots\", \"--varied-demo-data\"] + screen.flags"))
        // And the pictures are the ten the listing has places for, on both devices, in every locale of
        // the listing. The first three are what search results show: they carry the two imports.
        let names = ["01_verdict", "02_screenshots", "03_email_results", "04_email", "05_dashboard", "06_receipt",
                     "07_pauseplan", "08_subscription", "09_analysis", "10_catalog"]
        for name in names { XCTAssertTrue(body.contains("\"\(name)\""), name) }
        let plan = try captionPlan()
        XCTAssertEqual(plan.frames.map(\.file), names)
        for listing in try listings() {
            XCTAssertNotNil(plan.locales[listing.locale], "captions.json has no \(listing.locale)")
            for device in ["iphone-6.9", "ipad-13"] {
                let folder = "store/\(listing.locale)/\(device)"
                let path = root.appendingPathComponent("AppStoreScreenshots/\(folder)").path
                let files = try FileManager.default.contentsOfDirectory(atPath: path).filter { $0.hasSuffix(".png") }.sorted()
                XCTAssertEqual(files, names.map { $0 + ".png" }, folder)
            }
        }
    }

    // MARK: - The words over the pictures

    private struct CaptionPlan: Decodable {
        struct Place: Decodable { let capture: String; let language: String }
        struct Frame: Decodable { let file: String; let theme: String }
        struct Caption: Decodable { let eyebrow: String; let headline: String }
        let locales: [String: Place]
        let frames: [Frame]
        let captions: [String: [String: Caption]]
    }

    private func captionPlan() throws -> CaptionPlan {
        let file = root.appendingPathComponent("AppStoreScreenshots/captions.json")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: file.path), "Sources aren't readable from this test run")
        return try JSONDecoder().decode(CaptionPlan.self, from: Data(contentsOf: file))
    }

    /// The captions (`AppStoreScreenshots/captions.json`, set over the pictures by
    /// `scripts/store_frames.swift`) are held as the listing is: every language captions every
    /// picture, a feature is called what the app calls it, the one picture of a screen that needs
    /// Pro says so (App Review 2.3.2), and the count of services is the catalog's.
    func testTheCaptionsOverThePicturesAreHeldToTheApp() throws {
        let plan = try captionPlan()
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(contentsOf: root.appendingPathComponent("Pausely/Localizable.xcstrings"))) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        func name(_ key: String, in language: String) -> String? {
            guard language != "en" else { return key }
            let unit = ((strings[key]?["localizations"] as? [String: Any])?[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
        XCTAssertEqual(Set(plan.locales.keys), Set(try listings().map(\.locale)))
        XCTAssertTrue(ProFeature.allCases.contains(.pausePlan), "Pause Plan's picture says it needs Pro")
        for language in Set(plan.locales.values.map(\.language)).sorted() {
            let captions = try XCTUnwrap(plan.captions[language], language)
            XCTAssertEqual(Set(captions.keys), Set(plan.frames.map(\.file)), language)
            // The two imports are called what the app calls them; the privacy picture by the description's own heading.
            for (file, key) in [("02_screenshots", "Import from screenshots"), ("03_email_results", "Import from email")] {
                let appsName = try XCTUnwrap(name(key, in: language), "\(key) in \(language)")
                XCTAssertEqual(captions[file]?.eyebrow, appsName, "\(language) over \(file)")
            }
            let description = try XCTUnwrap(try listings().first { $0.language == language }).description.lowercased()
            let privacy = try XCTUnwrap(captions["04_email"]?.eyebrow.lowercased(), language)
            XCTAssertTrue(description.contains(privacy), "\(language): \"\(privacy)\" is not the description's heading")
            for (file, key) in [("06_receipt", "Savings Receipt"), ("07_pauseplan", "Pause Plan"), ("09_analysis", "Insights")] {
                let appsName = try XCTUnwrap(name(key, in: language), "\(key) in \(language)")
                XCTAssertNotNil(captions[file]?.eyebrow.range(of: appsName, options: .caseInsensitive),
                                "\(language) doesn't call \(key) \"\(appsName)\" over \(file)")
            }
            XCTAssertEqual(captions["07_pauseplan"]?.eyebrow.contains("Pausely Pro"), true, language)
            let services = try number(#"\d+"#, in: try XCTUnwrap(captions["10_catalog"]?.eyebrow))
            // No caption speaks of servers: under the email picture the app says what you add goes to your
            // account, so "nothing reaches our servers" was untrue (2026-11-30).
            let all = captions.values.map { $0.eyebrow + " " + $0.headline }.joined(separator: "\n")
            for word in ["server", "serveur", "servidor", "Server", "サーバー", "خادم", "خوادم"] {
                XCTAssertFalse(all.localizedCaseInsensitiveContains(word), "\(language): a caption speaks of \(word)")
            }
            // A caption names the iPhone, never the iPad: the frames say iPad on the iPad's pictures (`store_frames`).
            XCTAssertFalse(all.contains("iPad"), "\(language): the iPhone's pictures would say iPad")
            if language == "en" {
                // Held as the listing is: nothing the importers can't vouch for, nothing the release build lacks.
                let said = captions.values.map { ($0.eyebrow + " " + $0.headline).lowercased() }.joined(separator: "\n")
                for word in ["scan", "bank", "automatic", "instant", "one tap", "sign in with google", "gmail"] {
                    XCTAssertFalse(said.contains(word), "a caption says \(word)")
                }
            }
            XCTAssertLessThanOrEqual(services, CatalogData.entries.count, language)
            XCTAssertGreaterThan(services + 100, CatalogData.entries.count, language)
        }
    }
}
