import XCTest

/// Walks through the app the way a new user would and saves a screenshot and the accessibility
/// tree of every screen. Used for design reviews and App Store screenshots.
///
/// Skipped unless `PAUSELY_TOUR_DIR` is set, for example:
///   TEST_RUNNER_PAUSELY_TOUR_DIR=/tmp/tour xcodebuild test -only-testing:PauselyUITests/ScreenTourTests ...
@MainActor
final class ScreenTourTests: XCTestCase {

    private var outputDir: URL!
    private var step = 0
    /// With `PAUSELY_TOUR_AUDIT=1`, every captured screen also goes through the system's accessibility
    /// audit (contrast, text clipping, hit regions, missing descriptions, Dynamic Type), and what it finds
    /// is appended to `audit.txt` in the tour folder. The gold standard asks for that file to be empty.
    private var auditing: Bool { ProcessInfo.processInfo.environment["PAUSELY_TOUR_AUDIT"] == "1" }

    override func setUpWithError() throws {
        let path = ProcessInfo.processInfo.environment["PAUSELY_TOUR_DIR"] ?? ""
        try XCTSkipIf(path.isEmpty, "Set PAUSELY_TOUR_DIR to run the screen tour")
        // On an iPhone the runner cannot write to the Mac: a path that is not absolute is inside the runner's own
        // container (for example `tmp/tour`), copied back with `xcrun devicectl device copy from`.
        outputDir = path.hasPrefix("/") ? URL(fileURLWithPath: path)
            : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        continueAfterFailure = true
        // `PAUSELY_TOUR_ORIENTATION=landscape`: the device on its side. iPad allows it; iPhone is
        // portrait only and stays as it is. Until 2026-11-17 no tour had turned an iPad.
        XCUIDevice.shared.orientation = ProcessInfo.processInfo.environment["PAUSELY_TOUR_ORIENTATION"] == "landscape" ? .landscapeLeft : .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    // MARK: - Tours

    /// Extra launch arguments for a variant of the tour: `PAUSELY_TOUR_VARIANT=ar` (Arabic, right
    /// to left), `de`, `es`, `fr`, `ja`, `ko` (the other languages, each in its own country's formats) or
    /// `big` (the largest text size) or `xxxl` (the largest size at which rows are still side by side).
    /// Bold Text is not a variant: it is the simulator's own setting (see CLAUDE.md), switched on
    /// before a run and off after it.
    private var variantArguments: [String] {
        switch ProcessInfo.processInfo.environment["PAUSELY_TOUR_VARIANT"] ?? "" {
        case "ar": return ["-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA"]
        case "de": return ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        case "es": return ["-AppleLanguages", "(es)", "-AppleLocale", "es_ES"]
        case "fr": return ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        case "ja": return ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        case "ko": return ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        case "big": return ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        // The largest of the ordinary sizes: rows are still side by side here, with a third more
        // text in them than at the default, so this is where a row runs out of width first.
        case "xxxl": return ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        default: return []
        }
    }

    /// The first launch, walked the way a new person walks it. Every step has to arrive: a walk
    /// that carried on without one filed the first question under the tally's name, twice, and
    /// nobody was told.
    func testFirstLaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-state"] + variantArguments
        app.launch()
        let myGuess = app.buttons["getStartedButton"]
        XCTAssertTrue(myGuess.waitForExistence(timeout: 30), "The first question did not appear")
        sleep(2)
        capture(app, "firstrun-guess")

        // The question is whole: it ends above the slider that answers it. At the largest text
        // size the number and the slider were drawn across its fourth line.
        let question = app.staticTexts["firstRunQuestion"]
        let slider = app.sliders["guessSlider"]
        XCTAssertTrue(question.exists && slider.exists)
        XCTAssertLessThanOrEqual(question.frame.maxY, slider.frame.minY, "The slider is drawn over the question")

        if !myGuess.isHittable {
            bringIntoView(app, myGuess)
            sleep(1)
            capture(app, "firstrun-guess-scroll1")
        }
        XCTAssertTrue(myGuess.isHittable, "\"That's my guess\" cannot be reached")
        XCTAssertTrue(myGuess.tap(until: app.buttons["noneOfTheseButton"].exists, within: 20), "\"That's my guess\" did not lead to the tally")
        sleep(1)

        var sawPriceSheet = false
        for name in ["Netflix", "Spotify", "Apple Music", "iCloud+"] where app.buttons[name].exists && app.buttons[name].isHittable {
            app.buttons[name].tap()
            // Where the catalog has no dated price in this currency, the slip asks for one.
            let price = app.textFields["priceField"]
            if price.waitForExistence(timeout: 1) {
                if !sawPriceSheet { capture(app, "firstrun-price"); sawPriceSheet = true }
                // With plans to tap (the price book's, in won for one), the sheet leaves the keyboard down:
                // the walk taps the field, as a person who types a price does.
                if (price.value(forKey: "hasKeyboardFocus") as? Bool) != true {
                    XCTAssertTrue(price.tap(until: (price.value(forKey: "hasKeyboardFocus") as? Bool) == true, within: 4),
                                  "The price field did not take the keyboard")
                }
                price.typeText("10")
                app.buttons["priceSaveButton"].tap()
                sleep(1)
            }
        }
        let showTotal = app.buttons["showTotalButton"]
        XCTAssertTrue(showTotal.waitForExistence(timeout: 10), "None of the four services could be tapped")
        sleep(1)
        capture(app, "firstrun-tally")

        // With something on the slip there is still a service on screen to tap. At the largest
        // text size the slip met the heading and there was none.
        let services = app.scrollViews.firstMatch.buttons.allElementsBoundByIndex.filter { $0.identifier != "firstRunBack" }
        XCTAssertTrue(services.contains { $0.isHittable }, "The slip leaves no service on screen")

        let keep = app.buttons["keepListButton"]
        XCTAssertTrue(showTotal.tap(until: keep.exists, within: 20), "\"Show me the total\" did not lead to the total")
        sleep(3)
        capture(app, "firstrun-reveal")
        if !keep.isHittable {
            // More than one screen down at the largest text size.
            bringIntoView(app, keep)
            sleep(1)
            capture(app, "firstrun-reveal-scroll1")
        }
        XCTAssertTrue(keep.isHittable, "\"Keep my list\" cannot be reached")
        // The age check on a device that has not answered it, the account form on one that has.
        // On iPad the two used to open at once and neither stayed: the walk was back on the total.
        let ageCheck = app.buttons["ageGateContinueButton"]
        let form = app.buttons["createAccountButton"]
        XCTAssertTrue(keep.tap(until: ageCheck.exists || form.exists, within: 20),
                      "\"Keep my list\" led to neither the age check nor the account form")
        sleep(2)
        capture(app, "firstrun-account")
    }

    func testMainTabs() throws {
        let app = launchDemo()
        capture(app, "dashboard")
        scrollCapture(app, "dashboard")

        for (index, name) in ["subscriptions", "insights", "profile"].enumerated() {
            let app = launchDemo(tab: index + 1)
            capture(app, name)
            scrollCapture(app, name)
        }
    }

    func testSubscriptionScreens() throws {
        let app = launchDemo(tab: 1)
        let firstRow = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Netflix' OR label CONTAINS[c] 'Spotify'")).firstMatch
        if firstRow.waitForExistence(timeout: 5) {
            firstRow.tap()
            sleep(2)
            capture(app, "subscription-detail")
            scrollCapture(app, "subscription-detail")
            // By identifier. By its English name the button was found in English only, and in every
            // other language this walk ended here without a capture or a word (seen 2026-11-16).
            tap(app, "cancelSubscriptionButton")
            sleep(2)
            capture(app, "subscription-cancel")
            scrollCapture(app, "subscription-cancel")
        } else {
            missed("subscription-detail: no row to open on the list")
        }
    }

    func testAddFlow() throws {
        let app = launchDemo()
        // By identifier, for the same reason as the walk above.
        tap(app, "homeAddButton")
        let search = app.descendants(matching: .any)["catalogSearchField"].firstMatch
        // This is the first test of a run, begun while the machine is still busy with the build,
        // and a tap then is sometimes lost: once more, if the button is still there to tap.
        if !search.waitForExistence(timeout: 8), app.buttons["homeAddButton"].firstMatch.isHittable { tap(app, "homeAddButton") }
        // Captured either way, so what did open can be seen; the line in the misses file says
        // when it was not the catalog.
        if !search.waitForExistence(timeout: 8) { missed("add: the catalog did not open from Home") }
        sleep(1)
        capture(app, "add")
        scrollCapture(app, "add")
    }

    func testSingleScreens() throws {
        let screens: [(flags: [String], name: String)] = [
            (["--demo-verdict"], "verdict"), (["--demo-kept"], "kept"), (["--demo-cancelled"], "cancelled"),
            (["--demo-cancel"], "cancel"), (["--demo-receipt"], "receipt"),
            // On the varied list, which has several streaming services. On the first list there is one,
            // so both of these were captures of "Add two or more streaming services" (seen 2026-11-16).
            (["--varied-demo-data", "--demo-pause-plan"], "pauseplan"),
            (["--varied-demo-data", "--demo-pause-plan", "--demo-plan-active"], "pauseplan-active"),
            (["--demo-paywall"], "paywall"), (["--demo-browser"], "browser"), (["--demo-tier"], "plan"),
            (["--demo-custom-add"], "custom"), (["--demo-subscription"], "manage"), (["--demo-subscription-edit"], "edit"),
            (["--demo-price-history"], "pricehistory"),
            (["--demo-inbox"], "inbox"), (["--demo-gmail-results"], "inbox-results"), (["--demo-imap-connect"], "inbox-connect"),
            (["--demo-wrapped"], "year"), (["--demo-auth"], "welcome"), (["--demo-auth=signup"], "signup"),
            (["--demo-auth=signin"], "signin"), (["--demo-age-gate"], "age"),
            (["--demo-settings=notifications"], "notifications"), (["--demo-settings=privacy"], "privacy"),
            (["--demo-settings=help"], "help"), (["--demo-settings=currency"], "currency"),
            (["--demo-settings=export"], "export"), (["--demo-settings=language"], "language"),
            (["--demo-whats-new"], "whatsnew"), (["--demo-auth=verify"], "emailcode"),
            (["--demo-auth=reset"], "resetpassword"), (["--demo-auth=newpassword"], "newpassword"),
            (["--empty-demo-data", "--demo-tab=0"], "home-empty"), (["--empty-demo-data", "--demo-tab=1"], "list-empty"),
            (["--empty-demo-data", "--demo-tab=2"], "insights-empty"),
        ]
        // `PAUSELY_TOUR_ONLY=paywall,age` captures only those screens: a quick second look after a fix.
        let only = Set((ProcessInfo.processInfo.environment["PAUSELY_TOUR_ONLY"] ?? "").split(separator: ",").map(String.init))
        for screen in screens where only.isEmpty || only.contains(screen.name) {
            let app = XCUIApplication()
            app.launchArguments = ["--uitesting", "--demo-mode"] + withList(screen.flags) + variantArguments
            app.launch()
            sleep(3)
            capture(app, screen.name)
            scrollCapture(app, screen.name)
        }
    }

    /// Every page is followed to its last line, however many screens down that is at the reader's
    /// text size: a scroll that changes nothing ends it, and this many is the most. Until 2026-11-17
    /// a page was followed one scroll down unless it was named, and at the largest text size that
    /// left the lower half of most pages on no capture at all (97 of 160 states). Each scroll is half
    /// a screen (`scrollHalfAScreen`), so this many reaches as deep as sixteen swipes did.
    private static let mostScrolls = 24

    /// Lists of one kind of row, thousands of points long: two scrolls show what a row is.
    private static let sampledLists: [String: Int] = ["currency": 2, "browser": 2, "browser-category": 2, "add": 2]

    /// Pages longer than a screen at every size: a first scroll that moves nothing there is a
    /// lost swipe, tried once more and written down if it is lost again. The results of a mailbox
    /// ("Cancelled" is the last section; a row drawn too dim to read there was once seen only on
    /// iPad) and the reveal (what is under "Keep my list" ends the page at the largest text size).
    private static let knownToBeLong: Set<String> = ["inbox-results", "reveal-good"]

    /// The eight App Store captures, as files named the way `AppStoreScreenshots/` holds them.
    /// Run on the 6.9-inch iPhone and the 13-inch iPad with `PAUSELY_TOUR_DIR` set, then copy the
    /// eight files over. Every screen is of one list (the varied one), so the figures on one
    /// capture are the figures on the next, and each is launched with `--screenshots`: no
    /// one-time permission card, and no feature the release build does not have. The formats are
    /// Canada's, as the listing's first captures were; the clock is set from outside
    /// (`xcrun simctl status_bar <device> override --time 9:41 …`) once the simulator is up.
    func testStoreScreenshots() throws {
        let screens: [(flags: [String], file: String)] = [
            (["--demo-verdict=Netflix"], "01_verdict"),
            // The two imports, where search results show the first three pictures: the screenshot importer's
            // review, what an email search found (with room on the list, `--demo-pro`, so its button adds),
            // and the inboxes under the privacy promise.
            (["--demo-screenshot-import=results"], "02_screenshots"),
            (["--demo-gmail-results", "--demo-pro"], "03_email_results"),
            (["--demo-inbox", "--reset-inbox"], "04_email"),
            (["--demo-tab=0"], "05_dashboard"),
            (["--demo-receipt=plain"], "06_receipt"),
            (["--demo-pause-plan"], "07_pauseplan"),
            (["--demo-subscription=Netflix"], "08_subscription"),
            (["--demo-tab=2"], "09_analysis"),
            (["--demo-browser"], "10_catalog"),
        ]
        // `PAUSELY_STORE_LOCALE=fr_FR` takes them in that language and that country's money and dates,
        // one run for each of the listing's locales, the set's own (`scripts/store_capture.sh`, `PAUSELY_TOUR_ONLY`).
        let locale = ProcessInfo.processInfo.environment["PAUSELY_STORE_LOCALE"] ?? "en_CA"
        let language = String(locale.prefix { $0 != "_" })
        for screen in screens where wanted(screen.file) {
            let app = XCUIApplication()
            app.launchArguments = ["--uitesting", "--demo-mode", "--screenshots", "--varied-demo-data"] + screen.flags
                + ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
                // A currency or language once chosen on this simulator would win over the locale.
                + ["-selected_currency", "", "-app_language", "system"]
            app.launch()
            sleep(4)
            // The inboxes under the privacy promise. On the iPad the promise is brought to the top, so it and every row
            // are in the picture. On the iPhone the page is taken as it opens: scrolled, its title and intro showed
            // through the bar as ghost text (and the Japanese intro was cut in half); there the last row runs off the foot.
            if screen.file == "04_email", app.windows.firstMatch.frame.width > 600 { bringToTop(app, "inboxPrivacyNote") }
            let png = XCUIScreen.main.screenshot().pngRepresentation
            try png.write(to: outputDir.appendingPathComponent(screen.file + ".png"))
        }
    }

    /// Scrolls until the element's top is just under the navigation bar: dragged, and held at the end so the
    /// page does not glide on past it.
    private func bringToTop(_ app: XCUIApplication, _ identifier: String) {
        let element = app.descendants(matching: .any)[identifier].firstMatch
        guard element.waitForExistence(timeout: 5) else { return missed("\(identifier): not on the page") }
        let window = app.windows.firstMatch.frame
        let bar = app.navigationBars.firstMatch
        let top = bar.exists ? bar.frame.maxY + 12 : window.minY + 120
        let distance = element.frame.minY - top
        guard distance > 4 else { return }
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.width * 0.12, dy: window.height * 0.75))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -distance)),
                   withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
    }

    /// States no launch argument opens by itself: rows that depend on what is in the list, dialogs, a
    /// search with no match, the sheets behind a row. Each is opened here and captured like a screen.
    /// Nothing here reaches the network: sign-in, codes and purchases are left to their own tests.
    func testStates() throws {
        let varied = ["--varied-demo-data"]
        let large = ["--large-demo-data", "--demo-currency=IDR"]

        // What a list with one of everything shows on the tabs.
        for (tab, name) in [(0, "home-varied"), (1, "list-varied"), (2, "insights-varied")] where wanted(name) {
            let app = launch(varied + ["--demo-tab=\(tab)"])
            capture(app, name)
            scrollCapture(app, name)
        }

        // One subscription of each kind on its own screens, and the screens that read the list.
        let screens: [(flags: [String], name: String)] = [
            (varied + ["--demo-subscription=Disney+"], "manage-trial"),
            (varied + ["--demo-subscription=Hulu"], "manage-cancelled"),
            (varied + ["--demo-subscription=Adobe Creative Cloud"], "manage-undated"),
            (varied + ["--demo-subscription=Duolingo"], "manage-abroad"),
            (varied + ["--demo-verdict=Disney+"], "verdict-trial"),
            (varied + ["--demo-verdict=Spotify"], "verdict-wentup"),
            (varied + ["--demo-verdict=Duolingo"], "verdict-abroad"),
            (varied + ["--demo-subscription-edit=Adobe Creative Cloud"], "edit-undated"),
            (varied + ["--demo-price-history=Spotify"], "pricehistory-changed"),
            (varied + ["--demo-cancel=Peloton"], "cancel-other"),
            (varied + ["--demo-pause-plan"], "pauseplan-setup"),
            (varied + ["--demo-pause-plan", "--demo-plan-active"], "pauseplan-running"),
            (varied + ["--demo-receipt=plain"], "receipt-one"),
            (varied + ["--demo-wrapped=list"], "year-varied"),
            (["--empty-demo-data", "--demo-receipt=plain"], "receipt-empty"),
            (["--empty-demo-data", "--demo-wrapped=list"], "year-empty"),
            (["--empty-demo-data", "--demo-settings=export"], "export-empty"),
            (["--demo-age-gate=underage"], "age-underage"),
            (["--demo-age-gate=locked"], "age-locked"),
            (varied + ["--demo-verdict=Netflix"], "verdict-usage"),
            // Put off nine weeks ago and renewed twice since: what waiting has cost.
            (["--demo-verdict=Netflix", "--demo-decide-later"], "verdict-waited"),
            (varied + ["--demo-verdict=Adobe Creative Cloud"], "verdict-undated"),
            (varied + ["--demo-verdict=Hulu"], "verdict-cancelled"),
            (["--fresh-demo-data", "--demo-savings", "--demo-verdict=Pausely Pro"], "verdict-own"),
            (["--empty-demo-data", "--demo-verdict"], "verdict-gone"),
            (varied + ["--demo-cancel=Apple One"], "cancel-apple"),
            (["--demo-first-run=reveal", "--demo-guess=105"], "reveal-good"),
            (["--demo-first-run=reveal", "--demo-guess=400"], "reveal-less"),
            (["--demo-dates"], "dates-several"),
            (varied + ["--demo-tab=0", "--demo-plan-active"], "home-plan"),
            (varied + ["--demo-tab=2", "--demo-plan-active"], "insights-plan"),
            (varied + ["--demo-subscription=Netflix", "--demo-plan-active"], "manage-plan"),
            // Someone signed in: an address only, as most accounts are, and one with a name. A demo
            // launch has no account, so until 2026-11-17 no capture showed the header people see.
            (varied + ["--demo-tab=3", "--demo-account"], "profile-account"),
            (varied + ["--demo-tab=3", "--demo-account=named", "--demo-pro"], "profile-named"),
            (varied + ["--demo-tab=3", "--demo-pro"], "profile-pro"),
            (varied + ["--demo-tab=3", "--demo-pro=trial"], "profile-pro-trial"),
            (varied + ["--demo-tab=3", "--demo-pro=ending"], "profile-pro-ending"),
            (varied + ["--demo-tab=3", "--demo-pro=problem"], "profile-pro-problem"),
            (varied + ["--demo-pause-plan", "--demo-pro"], "pauseplan-pro"),
            (["--fresh-demo-data", "--demo-tab=0", "--demo-waiting"], "home-waiting"),
            (["--quiet-demo-data", "--demo-tab=0"], "home-quiet"),
            (["--demo-splash"], "splash"),
            // A year of these is a nine-digit number of rupiah: does every amount still fit?
            (large + ["--demo-tab=0"], "home-large"),
            (large + ["--demo-tab=1"], "list-large"),
            (large + ["--demo-tab=2"], "insights-large"),
            (large + ["--demo-subscription=Coworking space"], "manage-large"),
            (large + ["--demo-subscription-edit=Adobe Creative Cloud"], "edit-large"),
            (large + ["--demo-verdict=Coworking space"], "verdict-large"),
            (large + ["--demo-wrapped=list"], "year-large"),
            (large + ["--demo-cancel=Coworking space"], "cancel-large"),
            (["--demo-paywall", "--demo-store-offline"], "paywall-offline"),
            (["--demo-paywall", "--demo-no-trial"], "paywall-notrial"),
            // Money already kept (the sample cancellations): the value line says so, beside Pro's yearly price.
            (["--demo-paywall", "--demo-savings"], "paywall-kept"),
            (["--demo-auth=signup", "--demo-form-problem"], "signup-problem"),
            (["--demo-auth=signin", "--demo-form-problem"], "signin-problem"),
            (["--demo-auth=verify", "--demo-form-problem"], "emailcode-problem"),
            (["--demo-auth=reset", "--demo-form-problem"], "resetpassword-problem"),
            (["--demo-auth=reset", "--demo-reset-code"], "resetpassword-code"),
            (["--demo-auth=newpassword", "--demo-form-problem"], "newpassword-problem"),
            (["--fresh-demo-data", "--demo-tab=0", "--demo-reminders=ask"], "home-reminders-ask"),
            (["--fresh-demo-data", "--demo-tab=0", "--demo-reminders=denied"], "home-reminders-denied"),
            (["--demo-settings=notifications", "--demo-reminders=ask"], "notifications-ask"),
            (["--demo-settings=notifications", "--demo-reminders=denied"], "notifications-denied"),
            (["--demo-settings=notifications", "--demo-reminders=on"], "notifications-on"),
            (["--demo-settings=notifications", "--demo-reminders=hidden"], "notifications-hidden"),
            (["--demo-settings=notifications", "--demo-reminders=late"], "notifications-late"),
            // The monthly check-in: the slip, its row on Home (in the first week of a month) and in Profile.
            (["--demo-checkin"], "checkin"),
            (["--demo-tab=0", "--demo-checkin=home"], "home-checkin"),
            (["--demo-tab=3", "--demo-checkin=home"], "profile-checkin"),
            // The setup questions after a first sign-up: the goal, and the reminder-lead question when iOS has never
            // asked for notifications (its caption says the prompt follows) and when reminders are already on.
            (["--demo-first-run-plan"], "plan-goal"),
            (["--demo-first-run-plan=lead", "--demo-reminders=ask"], "plan-lead-ask"),
            (["--demo-first-run-plan=lead", "--demo-reminders=on"], "plan-lead-on"),
            (["--empty-demo-data", "--demo-tab=0", "--demo-loading"], "home-loading"),
            (["--empty-demo-data", "--demo-tab=1", "--demo-loading"], "list-loading"),
            (["--empty-demo-data", "--demo-tab=2", "--demo-loading"], "insights-loading"),
            (["--empty-demo-data", "--demo-tab=0", "--demo-load-failed"], "home-notloaded"),
            (["--empty-demo-data", "--demo-tab=1", "--demo-load-failed"], "list-notloaded"),
            (["--empty-demo-data", "--demo-tab=2", "--demo-load-failed"], "insights-notloaded"),
            (["--quiet-demo-data", "--demo-pause-plan"], "pauseplan-few"),
            (varied + ["--demo-subscription=Apple One"], "manage-decide"),
            (["--demo-auth", "--demo-link-problem"], "welcome-linkproblem"),
            (["--fresh-demo-data", "--demo-tab=0", "--demo-notice"], "home-notice"),
            (["--fresh-demo-data", "--demo-tab=0", "--demo-banner"], "home-demobanner"),
            // The screenshot importer: its first page, rows as Apple Subscriptions gives them, a bank's feed as the
            // parser reads it (followed to its end), and a screenshot with nothing found.
            // Email import as the release build has it (`--release-flags`): every inbox by app password, Gmail first,
            // and Gmail's page for one; the privacy page, which then names it.
            (["--demo-inbox", "--reset-inbox", "--release-flags"], "inbox-release"),
            (["--demo-imap-connect=gmail-imap", "--release-flags"], "inbox-connect-gmail"),
            (["--demo-imap-connect=jane@outlook.com", "--release-flags"], "inbox-connect-outlook"),
            (["--demo-imap-connect=jane@contoso.onmicrosoft.com", "--release-flags"], "inbox-connect-work"),
            (["--demo-settings=privacy", "--release-flags"], "privacy-release"),
            (["--demo-import-invite"], "invite"),
            (["--demo-import-invite=added"], "invite-added"),
            (["--demo-screenshot-import=ready"], "import-ready"),
            (["--empty-demo-data", "--demo-screenshot-import=results"], "import-results"),
            (["--empty-demo-data", "--demo-screenshot-import=bank"], "import-bank"),
            (["--empty-demo-data", "--demo-screenshot-import=recurring"], "import-recurring"),
            (["--demo-screenshot-import=nothing"], "import-nothing"),
            // Reading, an image that could not be read (alone, and beside a read one), and a feed whose rows are partly
            // on the list already (one at another price, one the same).
            (["--demo-screenshot-import=reading"], "import-reading"),
            (["--demo-screenshot-import=unreadable"], "import-unreadable"),
            (["--empty-demo-data", "--demo-screenshot-import=bank-unreadable"], "import-bank-unreadable"),
            (["--empty-demo-data", "--demo-screenshot-import=bank-listed"], "import-bank-listed"),
            // A second screenshot that added nothing to the rows already read.
            (["--empty-demo-data", "--demo-screenshot-import=bank-nothing-new"], "import-nothing-new"),
            // A row's editor open (the gym's), and the review once the gym's name and day were corrected.
            (["--empty-demo-data", "--demo-screenshot-import=bank-editing"], "import-editor"),
            (["--empty-demo-data", "--demo-screenshot-import=bank-edited"], "import-edited"),
            // The other charges open, and a feed with no subscription in it (its other charges closed).
            (["--empty-demo-data", "--demo-screenshot-import=bank-others"], "import-bank-others"),
            (["--empty-demo-data", "--demo-screenshot-import=others-only"], "import-others-only"),
        ]
        for screen in screens where wanted(screen.name) {
            let app = launch(screen.flags)
            capture(app, screen.name)
            scrollCapture(app, screen.name)
        }

        // States behind a tap.
        state("home-year", varied + ["--demo-tab=0"], still: true) { app in self.tap(app, "spendPeriodToggle") }
        state("home-large-year", large + ["--demo-tab=0"], still: true) { app in self.tap(app, "spendPeriodToggle") }
        state("home-dates", varied + ["--demo-tab=0"]) { app in self.tap(app, "undatedRow") }
        // The calendar the system opens for a date: is the chosen day readable in the app's tint?
        state("dates-calendar", ["--demo-dates"], still: true) { app in
            self.tap(app, "addDate-Netflix")
            self.tap(app, "datePicker-Netflix")
        }
        state("home-decide", varied + ["--demo-tab=0"]) { app in self.tap(app, "decideRow") }
        // The sheet that chooses which to track, opened from Home: the importer opens the same one ("import-limit").
        state("home-picker", ["--fresh-demo-data", "--demo-tab=0", "--demo-waiting"]) { app in self.tap(app, "waitingRow") }
        state("list-nomatch", varied + ["--demo-tab=1"], still: true) { app in self.type(app, "subscriptionSearchField", "zzzz") }
        // The list's first row: a list builds its rows as they come near, so one further down does
        // not exist yet at the largest text size.
        state("list-swipe", varied + ["--demo-tab=1"], still: true) { app in self.swipeRow(app, named: "iCloud+") }
        state("list-remove", varied + ["--demo-tab=1"], still: true) { app in
            if self.swipeRow(app, named: "iCloud+") { self.tap(app, "swipeRemove") }
        }
        state("profile-signout", ["--fresh-demo-data", "--demo-tab=3"], still: true) { app in self.tap(app, "signOutButton") }
        state("help-open", ["--demo-settings=help"]) { app in self.tap(app, "faq-0") }
        state("currency-nomatch", ["--demo-settings=currency"], still: true) { app in self.type(app, "currencySearch", "zzzz") }
        state("privacy-delete", ["--demo-settings=privacy"], still: true) { app in self.tap(app, "deleteAccountButton") }
        state("browser-nomatch", ["--demo-browser"], still: true) { app in self.type(app, "catalogSearchField", "zzzzzz") }
        state("browser-category", ["--demo-browser"]) { app in
            // The second pill: the first is "All", and at the largest size the third is off the screen.
            let pill = app.buttons.matching(identifier: "categoryPill").element(boundBy: 1)
            if pill.waitForExistence(timeout: 4), pill.isHittable { pill.tap() }
        }
        state("plan-trial", ["--demo-tier"]) { app in
            self.tap(app, "tierTrialToggle")
            // The capture is of a trial only if the switch went on (it did not: see `tap`).
            if app.switches["tierTrialToggle"].firstMatch.value as? String != "1" { self.missed("tierTrialToggle: the switch did not turn on") }
        }
        state("paywall-monthly", ["--demo-paywall"]) { app in self.tap(app, "planMonthly") }
        state("custom-limit", varied + ["--demo-custom-add"]) { app in
            self.type(app, "serviceNameTextField", "Gym")
            self.type(app, "amountTextField", "30")
            self.tap(app, "addSubscriptionButton")
        }
        state("edit-noname", ["--demo-subscription-edit"]) { app in
            let name = app.descendants(matching: .any)["editNameField"].firstMatch
            if name.waitForExistence(timeout: 3), name.isHittable {
                // At the end of the name, wherever it wraps: a tap in the middle of the field left
                // the cursor in front of the name and deleted nothing.
                name.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.9)).tap()
                if app.keyboards.firstMatch.waitForExistence(timeout: 3) {
                    name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
                }
            }
            self.tap(app, "editSaveButton")   // the form says what is missing when asked to save
        }
        state("edit-discard", ["--demo-subscription-edit"], still: true) { app in
            self.type(app, "editAmountField", "9")
            self.tap(app, "editCancelButton")
        }
        state("manage-remove", ["--demo-subscription"], still: true) { app in self.tap(app, "removeSubscriptionButton") }
        // The rows under the facts, which the screen's own capture stops above at large text.
        state("manage-tools", ["--demo-subscription"]) { app in self.show(app, "pausePlanRow") }
        state("manage-usage", ["--demo-subscription"]) { app in self.tap(app, "usageRow") }
        state("manage-hours", ["--demo-subscription"]) { app in
            self.tap(app, "usageRow")
            self.tap(app, "enterUsageButton")
        }
        state("verdict-kept", varied + ["--demo-verdict=Apple One"]) { app in self.tap(app, "verdictKeepButton") }
        state("verdict-adddate", varied + ["--demo-verdict=Adobe Creative Cloud"]) { app in self.tap(app, "verdictAddDateButton") }
        // "Decide later" asks when (Netflix renews in five days), and a time chosen.
        state("verdict-later", ["--demo-verdict=Netflix", "--demo-reminders=on"]) { app in self.tap(app, "verdictLaterButton") }
        state("verdict-later-set", ["--demo-verdict=Netflix", "--demo-reminders=on"]) { app in
            self.tap(app, "verdictLaterButton")
            self.tap(app, "decideLater_tomorrow")
        }
        state("cancel-done", ["--demo-cancel"]) { app in self.tap(app, "iCancelledItButton") }
        state("receipt-share", ["--demo-receipt"], still: true) { app in self.tap(app, "receiptShare") }
        state("pauseplan-end", varied + ["--demo-pause-plan", "--demo-plan-active"], still: true) { app in self.tap(app, "endPausePlanButton") }
        // The page with inboxes connected and nothing found (no made-up search ends there).
        state("inbox-connected", ["--demo-inbox=connected"]) { _ in }
        state("inbox-nothing", ["--demo-inbox=nothing"]) { _ in }
        state("inbox-failed", ["--demo-inbox=failed"]) { _ in }
        state("inbox-add", ["--demo-inbox=nothing"]) { app in self.tap(app, "addInboxMainButton") }
        // Outlook chosen and Microsoft's page left without access (`--demo-signin`): said, with the other ways in.
        state("inbox-not-approved", ["--demo-inbox", "--reset-inbox", "--release-flags", "--demo-signin=refused"]) { app in
            self.tap(app, "connectMicrosoft")
        }
        state("inbox-connect-refused", ["--demo-imap-connect=jane@outlook.com", "--release-flags", "--demo-signin=refused"]) { app in
            self.tap(app, "microsoftSignInButton")
        }
        // The mailbox page as it usually is: the app password has just been copied, so there is
        // something to paste. With nothing on the clipboard the system greys its paste button
        // out, and that was all the tour had ever captured of it.
        if wanted("inbox-connect-paste") {
            UIPasteboard.general.string = "abcd-efgh-ijkl-mnop"
            state("inbox-connect-paste", ["--demo-imap-connect"]) { _ in }
            UIPasteboard.general.items = []
        }
        state("signup-rules", ["--demo-auth=signup"]) { app in self.type(app, "passwordTextField", "abc") }
        state("newpassword-rules", ["--demo-auth=newpassword"]) { app in self.type(app, "newPasswordField", "abc") }
        state("firstrun-tally-empty", ["--demo-first-run"]) { app in self.tap(app, "getStartedButton") }
        // The end of the grid: the last seven tiles are below the first screen, and no capture had
        // shown them (one had no site to ask for its logo and was a letter on every phone).
        state("firstrun-tally-end", ["--demo-first-run"]) { app in
            self.tap(app, "getStartedButton")
            sleep(1)
            app.swipeUp()
            sleep(2)
        }
        state("reveal-price", ["--demo-first-run=reveal"], still: true) { app in self.tap(app, "revealLine") }
        state("inbox-why", ["--demo-gmail-results"]) { app in self.tap(app, "foundRowWhy") }
        // What a bank's feed adds to an empty list: the outcome page after "Add 2 to my list".
        state("import-added", ["--empty-demo-data", "--demo-screenshot-import=bank"]) { app in
            self.tap(app, "confirmScreenshotImportButton")
        }
        state("import-listed-added", ["--empty-demo-data", "--demo-screenshot-import=bank-listed"]) { app in
            self.tap(app, "confirmScreenshotImportButton")
        }
        // Every row ticked on the free plan: seven for five places, so the choice of which opens; then Spotify swapped in.
        let tickEveryRow = { (app: XCUIApplication) in
            self.tick(app, "screenshotRow_Corner Gym")   // a name the catalog does not know starts unticked (R20)
            self.tap(app, "otherChargesToggle")
            for name in ["Hydro One", "Shell Oil", "Target", "Starbucks Store"] { self.tick(app, "screenshotRow_\(name)") }
            self.tap(app, "confirmScreenshotImportButton")
        }
        state("import-limit", ["--empty-demo-data", "--demo-screenshot-import=bank"]) { app in tickEveryRow(app) }
        state("import-limit-added", ["--empty-demo-data", "--demo-screenshot-import=bank"]) { app in
            tickEveryRow(app)
            for name in ["Shell Oil", "Spotify"] { self.tap(app, "freePickerRow_\(name)") }   // five come chosen: one swapped
            self.tap(app, "saveFreePickerButton")
        }
    }

    /// Launches with `flags`, does `open`, captures what is then on screen and follows the page to
    /// its end. `still` is for what a swipe would put away: a dialog, a menu, the keyboard over a
    /// search. Until 2026-11-17 no state behind a tap was followed, and at the largest text size
    /// most of them are longer than the screen: the reason a found subscription gives, the hours
    /// page, an open answer on Help and the list of kinds of inbox were each seen one screen deep.
    private func state(_ name: String, _ flags: [String], still: Bool = false, open: (XCUIApplication) -> Void) {
        guard wanted(name) else { return }
        let app = launch(flags)
        open(app)
        sleep(2)
        capture(app, name)
        if !still { scrollCapture(app, name) }
    }

    /// `PAUSELY_TOUR_ONLY=name1,name2` keeps a run to those screens or states.
    private func wanted(_ name: String) -> Bool {
        let only = Set((ProcessInfo.processInfo.environment["PAUSELY_TOUR_ONLY"] ?? "").split(separator: ",").map(String.init))
        return only.isEmpty || only.contains(name)
    }

    /// Every launch starts from a list it names; one that names none gets the demo list as it is
    /// first seen. Without this a screen opened on whatever the launch before it had left behind
    /// (a quiet Home showed another list's cancellation on its Savings Receipt).
    private func withList(_ flags: [String]) -> [String] {
        let lists = ["--fresh-demo-data", "--varied-demo-data", "--empty-demo-data", "--quiet-demo-data", "--large-demo-data"]
        return flags.contains(where: lists.contains) ? flags : flags + ["--fresh-demo-data"]
    }

    private func launch(_ flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode"] + withList(flags) + variantArguments
        app.launch()
        sleep(3)
        return app
    }

    /// Ticks a row by its tick, on the leading side: the middle of a row can be its price, which opens the price's own
    /// editor (in Arabic the price takes the left half, and the tour's tap on the middle opened it, 2026-11-28). The row
    /// is first brought clear of the buttons pinned under the page: a tap there on a row just above the screen's edge
    /// pressed "Add 3 to my list" instead.
    private func tick(_ app: XCUIApplication, _ identifier: String) {
        let row = app.descendants(matching: .any)[identifier].firstMatch
        guard row.waitForExistence(timeout: 4) else { return missed("\(identifier): not on the page") }
        bringIntoView(app, row)
        let screen = app.windows.firstMatch.frame
        for _ in 0..<6 where row.frame.maxY > screen.maxY - screen.height * 0.3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
        }
        guard row.isHittable, row.frame.maxY <= screen.maxY - screen.height * 0.15 else {
            return missed("\(identifier): could not be brought into reach")
        }
        let rightToLeft = ProcessInfo.processInfo.environment["PAUSELY_TOUR_VARIANT"] == "ar"
        row.coordinate(withNormalizedOffset: CGVector(dx: rightToLeft ? 0.94 : 0.06, dy: 0.3)).tap()
        sleep(1)
    }

    /// Scrolls until the element is on the screen, clear of its edges. `isHittable` is true for a
    /// field that sits just below the bottom edge at the largest text size, where a tap then lands
    /// on nothing and the keyboard never comes.
    private func bringIntoView(_ app: XCUIApplication, _ element: XCUIElement) {
        let screen = app.windows.firstMatch.frame
        // What sits in a bar stays where it is: dragging the page cannot move it, and on a sheet a
        // drag downwards is the gesture that closes it. (In Arabic the tour pulled the edit sheet
        // down again and again for a "Save" that was already in reach, until an event timed out
        // and the pass ended, 2026-11-16.)
        if element.isHittable, element.frame.maxY < screen.minY + 120 { return }
        // Far off in long drags, near in short ones so it is not carried past. Eight short drags
        // were two screens: at the largest text size "Sign out", "Delete account" and "Remove"
        // are further down than that, and their dialogs were captured as the page above them.
        for _ in 0..<40 {
            let frame = element.frame
            let below = frame.maxY > screen.maxY - 70
            let above = frame.minY < screen.minY + 70
            if element.isHittable && !below && !above { return }
            let far = frame.minY > screen.maxY + screen.height / 2 || frame.maxY < screen.minY - screen.height / 2
            let reach: CGFloat = far ? 0.25 : 0.125
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.5 - reach : 0.5 + reach))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.5 + reach : 0.5 - reach))
            from.press(forDuration: 0.05, thenDragTo: to)
            sleep(1)
        }
    }

    /// A step the walk could not take is written down: the capture that follows is then of the
    /// screen before it, under the name of the state that was meant.
    private func missed(_ what: String) {
        let file = outputDir.appendingPathComponent("tour_misses.txt")
        let line = "\(what)\n"
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    /// Scrolls to the element with this identifier and leaves it on screen.
    private func show(_ app: XCUIApplication, _ identifier: String) {
        let element = app.descendants(matching: .any)[identifier].firstMatch
        guard element.waitForExistence(timeout: 6) else { return missed("\(identifier): not on the page") }
        bringIntoView(app, element)
    }

    /// Taps the element with this identifier, scrolling to it if it is below the fold.
    private func tap(_ app: XCUIApplication, _ identifier: String) {
        let element = app.descendants(matching: .any)[identifier].firstMatch
        // A row far down a long page is not built until the page is scrolled towards it.
        if !element.waitForExistence(timeout: 4) {
            for _ in 0..<40 where !element.exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
                sleep(1)
            }
        }
        guard element.exists else { return missed("\(identifier): not on the page") }
        // The button itself where there is one: in Arabic a bar's "Save" came back as what holds it.
        let button = app.buttons[identifier].firstMatch
        var target = button.exists ? button : element
        bringIntoView(app, target)
        // A switch's element is its whole row, and a tap in the middle of the row lands on its
        // words, which do nothing: the control is the switch inside it ("plan-trial" was a
        // capture of the switch still off).
        if target.elementType == .switch, target.switches.firstMatch.exists { target = target.switches.firstMatch }
        guard target.isHittable else { return missed("\(identifier): could not be brought into reach") }
        // A tap that changes nothing on screen is made once more, as the app's other UI tests do
        // (`tap(until:)`): the simulator sometimes takes a touch back before it counts. One that
        // still changes nothing is written down. Until 2026-11-17 it was neither: the reasons a
        // found subscription gives were captured closed, under the name of the state that opens them.
        let before = Self.withoutAddresses(app.debugDescription)
        target.tap()
        sleep(1)
        guard Self.withoutAddresses(app.debugDescription) == before else { return }
        if target.exists, target.isHittable { target.tap(); sleep(1) }
        if Self.withoutAddresses(app.debugDescription) == before { missed("\(identifier): the tap brought nothing") }
    }

    /// Swipes the list's row for this subscription, scrolling to it first: at the largest text size
    /// it is below the fold, and swiping a row that is not there ended the whole pass.
    @discardableResult
    private func swipeRow(_ app: XCUIApplication, named name: String) -> Bool {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        guard row.waitForExistence(timeout: 4) else { return false }
        bringIntoView(app, row)
        guard row.isHittable else { return false }
        // The row's own actions are at its far end: the left in English, the right in Arabic
        // (a swipe to the left there opened "Details", and the remove dialog was never captured).
        if ProcessInfo.processInfo.environment["PAUSELY_TOUR_VARIANT"] == "ar" { row.swipeRight() } else { row.swipeLeft() }
        return true
    }

    private func type(_ app: XCUIApplication, _ identifier: String, _ text: String) {
        let field = app.descendants(matching: .any)[identifier].firstMatch
        guard field.waitForExistence(timeout: 4) else { return }
        bringIntoView(app, field)
        guard field.isHittable else { return }
        field.tap()
        // A field for a new password brings up the system's "Use Strong Password?" sheet in place of
        // the keyboard, and it covers the form ("signup-rules" was a capture of that sheet). Closed,
        // the field keeps the keyboard.
        if identifier.lowercased().contains("password"), app.buttons["GenerateStrongPasswordButton"].waitForExistence(timeout: 3) {
            app.buttons["xmark"].firstMatch.tap()
            sleep(1)
        }
        // Typing into a field that did not take the keyboard stops the whole run ("no keyboard focus").
        // At the largest text size the first tap can land before the screen has settled, so it is
        // made again at the field's centre, and nothing is typed when the keyboard still stays away.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            guard app.keyboards.firstMatch.waitForExistence(timeout: 3) else { return }
        }
        field.typeText(text)
    }

    // MARK: - Helpers

    private func launchDemo(tab: Int? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        // The demo list on every launch: without it the tabs show whatever the test before left behind.
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data"] + (tab.map { ["--demo-tab=\($0)"] } ?? []) + variantArguments
        app.launch()
        sleep(4)
        return app
    }

    @discardableResult
    private func scrollCapture(_ app: XCUIApplication, _ name: String) {
        let knownToBeLong = Self.knownToBeLong.contains(name)
        // Every place this page has been captured at. A scroll is compared with all of them, not
        // only the last: the audit puts a page at its end back at its top when it changes the text
        // size, a half-screen drag then lands short of the end, and the page went between those two
        // places until the last scroll (the three bank pages, twenty-four captures each, 2026-11-28).
        var captured = [lastTree]
        for index in 1...(Self.sampledLists[name] ?? Self.mostScrolls) {
            scrollHalfAScreen(app)
            // Until the scroll has come to rest: the audit measured rows where they had been a
            // moment earlier and called their contrast failed.
            sleep(2)
            // A screen that fits has nothing further down: a second capture of it would be the same
            // picture and the same audit again (on iPad that was most of them, and most of the time).
            var moved = Self.isNew(Self.atRest(app.debugDescription), among: captured)
            // A swipe that brings nothing is made once more, as a tap is (`tap(until:)`): the
            // simulator sometimes takes a touch back before it counts, and the page was then
            // taken to have ended. The mailbox results lost their first swipe twice (the largest
            // size and iPad, 2026-11-16); the mailbox page and a verdict were captured one screen
            // deep in one run of thirty-seven pages (2026-11-17). Two swipes that bring nothing
            // are the end of the page.
            if !moved {
                scrollHalfAScreen(app)
                sleep(2)
                moved = Self.isNew(Self.atRest(app.debugDescription), among: captured)
                if !moved, index == 1, knownToBeLong { missed("\(name): the page did not scroll") }
            }
            guard moved else { return }
            capture(app, "\(name)-scroll\(index)")
            captured.append(lastTree)
        }
    }

    /// A tree no capture of the page already shows.
    private static func isNew(_ tree: String, among captured: [String]) -> Bool {
        captured.allSatisfy { moved(from: $0, to: tree) }
    }

    /// Moves the page up by half the screen and lets go at rest. A swipe flings it on by however far
    /// its speed carries, about three quarters of a screen: on a page with buttons pinned under it
    /// that is more than the space between its title and the buttons, and at the largest text size
    /// the line under "Other charges" was cut by the buttons on one capture and by the top edge on
    /// the next (2026-11-28). Half a screen leaves a fifth of it on both captures.
    private func scrollHalfAScreen(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// Whether two trees show the page at different places: not the same elements, or one of them at
    /// least `leastMove` higher or lower. Less is the same place, settled slightly differently: after
    /// the audit a page at its end came to rest 2 to 6 points from where it had been captured.
    private static func moved(from old: String, to new: String) -> Bool {
        let before = heights(in: old), after = heights(in: new)
        guard Set(before.keys) == Set(after.keys) else { return true }
        return before.contains { abs($0.value - (after[$0.key] ?? $0.value)) >= leastMove }
    }

    /// Less than a line of text at the smallest size the tour reads.
    private static let leastMove: CGFloat = 16

    /// Each element of a tree by what it is (its line without its frame, and which of its kind it is)
    /// and how far down it sits.
    private static func heights(in tree: String) -> [String: CGFloat] {
        var seen: [String: Int] = [:], heights: [String: CGFloat] = [:]
        for line in tree.components(separatedBy: "\n") {
            guard let open = line.range(of: "{{"),
                  let close = line.range(of: "}}", range: open.upperBound..<line.endIndex) else { continue }
            let figures = line[open.upperBound..<close.lowerBound]
                .replacingOccurrences(of: "}, {", with: ", ")
                .split(separator: ",")
                .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard figures.count == 4 else { continue }
            let what = String(line[..<open.lowerBound]) + String(line[close.upperBound...])
            let count = seen[what, default: 0]
            seen[what] = count + 1
            heights["\(what)#\(count)"] = CGFloat(figures[1])
        }
        return heights
    }

    /// What was on screen at the last capture: every element and where it is.
    private var lastTree = ""

    /// The element tree without the addresses of its snapshot objects, which differ every time.
    private static func withoutAddresses(_ tree: String) -> String {
        tree.replacingOccurrences(of: "0x[0-9a-f]+", with: "", options: .regularExpression)
    }

    /// The tree as one capture of a page is compared with the next: without addresses, and
    /// without the figures in what its elements say. Where each element sits is kept, and that is
    /// what a scroll changes. A countdown ("Send a new code in 52 s") made a page that had come
    /// to rest look moved at every swipe: the code pages were captured sixteen times each at the
    /// largest text size.
    private static func atRest(_ tree: String) -> String {
        withoutAddresses(tree)
            .components(separatedBy: "\n")
            .map { line -> String in
                guard let said = line.range(of: "label: '") else { return line }
                return String(line[..<said.upperBound]) + line[said.upperBound...].filter { !$0.isNumber }
            }
            .joined(separator: "\n")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        step += 1
        let base = String(format: "%@-%02d-%@", name.components(separatedBy: "-").first ?? name, step, name)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: outputDir.appendingPathComponent(base + ".png"))
        let tree = app.debugDescription
        lastTree = Self.atRest(tree)
        try? tree.write(to: outputDir.appendingPathComponent(base + ".txt"), atomically: true, encoding: .utf8)
        if auditing { audit(app, base) }
    }

    /// Runs the system accessibility audit on what is showing and records each issue instead of failing,
    /// so one run lists everything there is to fix.
    ///
    /// Three kinds of finding are written to their own files instead of `audit.txt`, each with the reason:
    /// - `audit_behind_bars.txt`: an element that, at this scroll position, sits behind the tab bar, the
    ///   status bar's strip or a navigation bar. The audit measures the row through the bar and calls it
    ///   low contrast or clipped; scrolled clear of the bar, the same row passes. (Found by looking up
    ///   the frame of every contrast finding on the four tabs: all of them were under a bar.) Also a
    ///   navigation bar's own button, measured while the page is scrolled under it.
    /// - `audit_system_bar.txt`: titles of navigation-bar buttons. iOS does not grow those with the text
    ///   size; it offers the Large Content Viewer for them instead. Also iPad's tab-bar titles and the
    ///   system keyboard with its suggestions.
    /// - `audit_decided.txt`: an amount field, reported as text that cannot grow at every size. It can
    ///   not: a field holds one line, so an amount as wide as the screen is drawn smaller instead of
    ///   being cut off (`AmountFit`, held by `ScreenRulesTests`).
    ///
    /// An element is placed by where it sat when the capture was taken. The audit changes the text
    /// size while it works and the page comes to rest somewhere else, so the frame it hands back is
    /// not where the element was measured (a title under the bar came back 46 points lower).
    private func audit(_ app: XCUIApplication, _ screen: String) {
        var counted: [String] = [], behindBars: [String] = [], systemBar: [String] = [], noElement: [String] = [], decided: [String] = []
        let tabBar = app.tabBars.firstMatch
        // Twelve points either side of a bar are counted with it: that is how far its edge fades the page.
        let tabBarTop = tabBar.exists ? tabBar.frame.minY - 12 : CGFloat.infinity
        let statusBarBottom = app.windows.firstMatch.exists ? max(54, app.windows.firstMatch.frame.minY + 54) : 54
        let navigationBar = app.navigationBars.firstMatch
        let topBarBottom = navigationBar.exists ? max(statusBarBottom, navigationBar.frame.maxY) : statusBarBottom
        let barButtons = Set(app.navigationBars.buttons.allElementsBoundByIndex.map { $0.identifier.isEmpty ? $0.label : $0.identifier })
        // The system keyboard and the bar of suggestions above it are not the app's to describe.
        let keyboardTop = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY - 60 : CGFloat.infinity
        var places = Places()
        if let snapshot = try? app.snapshot() { places.read(snapshot, inBar: false) }
        let pageIsUnderTheBar = places.content.contains { $0.minY < topBarBottom - 1 && $0.maxY > statusBarBottom && $0.height < 200 }
        let amountFields: Set = ["editAmountField", "amountTextField", "tierAmountField"]
        do {
            try app.performAccessibilityAudit { issue in
                let element = issue.element.map { $0.identifier.isEmpty ? $0.label : $0.identifier } ?? ""
                let reported = issue.element?.frame ?? .zero
                let frame = places.whenCaptured(element, reported: reported)
                // The detail carries what the audit says it measured.
                let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                let place = "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
                // An issue with no place and no name cannot be looked up on the capture, so the line
                // says what the audit did hand over: no element at all, or one that is not on screen.
                var unplaced = ""
                if frame == .zero, element.isEmpty {
                    unplaced = issue.element.map { " | element: type \($0.elementType.rawValue), \($0.exists ? "exists" : "not in the tree")" } ?? " | no element given"
                }
                let line = "\(screen) | \(issue.auditType.name) | \(issue.compactDescription) | \(element.prefix(80)) | \(place) | \(detail.prefix(200))\(unplaced)"
                let isTheBarsOwn = barButtons.contains(element) || places.inBars.contains(element)
                // The app draws its text with SwiftUI; a bare UILabel is the system's own (on iPad, the
                // four titles in the tab bar at the top), which iOS sizes itself.
                if issue.element == nil {
                    // The audit hands over no element for these (it does on the launch mark, a
                    // screen with no text at all), so there is nothing to look up or change. They
                    // are kept in a file of their own and counted there.
                    noElement.append(line)
                } else if issue.auditType == .dynamicType, barButtons.contains(element) || detail.contains("this UILabel") {
                    systemBar.append(line)
                } else if issue.auditType == .dynamicType, amountFields.contains(element) {
                    decided.append(line)
                } else if frame != .zero, frame.minY >= keyboardTop {
                    systemBar.append(line)
                } else if isTheBarsOwn {
                    if issue.auditType == .contrast, pageIsUnderTheBar { behindBars.append(line) } else { counted.append(line) }
                } else if frame != .zero, frame.maxY > tabBarTop || frame.minY < topBarBottom + 12 {
                    behindBars.append(line)
                } else {
                    counted.append(line)
                }
                return true
            }
        } catch {
            counted.append("\(screen) | audit could not run | \(error.localizedDescription)")
        }
        // Not the system's audit, the tour's own: a scroll view is only as wide as what it holds, so
        // one with little in it shrinks, sits in the middle and leaves its screen unpainted beside it
        // (the empty Insights tab did, in Arabic, at the largest text and on iPad).
        // Checked at phone width, and only for a scroll view that reaches the top of the screen: a
        // sheet or a menu starts lower and is rightly narrower than the window, here and on iPad.
        let window = app.windows.firstMatch.frame.width
        if window < 500 {
            for scroll in app.scrollViews.allElementsBoundByIndex + app.collectionViews.allElementsBoundByIndex
            where scroll.exists && scroll.frame.minY < 10 && scroll.frame.height > 200 && scroll.frame.width < window - 1 {
                counted.append("\(screen) | layout | Scroll view narrower than its screen |  | \(Int(scroll.frame.minX)),\(Int(scroll.frame.minY)) \(Int(scroll.frame.width))x\(Int(scroll.frame.height)) | \(Int(scroll.frame.width)) points wide in a \(Int(window))-point window")
            }
        }
        append(counted, to: "audit.txt")
        append(behindBars, to: "audit_behind_bars.txt")
        append(systemBar, to: "audit_system_bar.txt")
        append(noElement, to: "audit_no_element.txt")
        append(decided, to: "audit_decided.txt")
    }

    /// Where the named things on screen were when a capture was taken.
    private struct Places {
        /// Every frame a name was seen at (a list has many rows that say "Entertainment").
        var byName: [String: [CGRect]] = [:]
        /// The names of what a navigation bar holds: its title and its buttons.
        var inBars: Set<String> = []
        /// The frames of everything named that is not part of a navigation bar.
        var content: [CGRect] = []

        mutating func read(_ snapshot: XCUIElementSnapshot, inBar: Bool) {
            let inBar = inBar || snapshot.elementType == .navigationBar
            let name = snapshot.identifier.isEmpty ? snapshot.label : snapshot.identifier
            if !name.isEmpty, snapshot.elementType != .navigationBar {
                byName[name, default: []].append(snapshot.frame)
                if inBar { inBars.insert(name) } else if snapshot.elementType == .staticText { content.append(snapshot.frame) }
            }
            for child in snapshot.children { read(child, inBar: inBar) }
        }

        /// The frame the element had in the capture: the one of that name with the size the audit
        /// reports, when there is exactly one; otherwise what the audit reports.
        func whenCaptured(_ name: String, reported: CGRect) -> CGRect {
            guard reported != .zero, let seen = byName[name] else { return reported }
            let same = seen.filter { abs($0.width - reported.width) < 1.5 && abs($0.height - reported.height) < 1.5 && abs($0.minX - reported.minX) < 1.5 }
            let distinct = same.reduce(into: [CGRect]()) { list, frame in
                if !list.contains(where: { abs($0.minY - frame.minY) < 1.5 }) { list.append(frame) }
            }
            return distinct.count == 1 ? distinct[0] : reported
        }
    }

    private func append(_ lines: [String], to file: String) {
        guard !lines.isEmpty else { return }
        let url = outputDir.appendingPathComponent(file)
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (existing + lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

private extension XCUIAccessibilityAuditType {
    /// The kind of issue, in a word, for the audit file.
    var name: String {
        switch self {
        case .contrast: return "contrast"
        case .elementDetection: return "element not detected"
        case .hitRegion: return "hit region"
        case .sufficientElementDescription: return "description"
        case .dynamicType: return "dynamic type"
        case .textClipped: return "text clipped"
        case .trait: return "trait"
        default: return "other(\(rawValue))"
        }
    }
}
