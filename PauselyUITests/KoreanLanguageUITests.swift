import XCTest

/// Korean, the app's seventh language (2026-12-06). An iPhone set to Korean in Korea opens Pausely in Korean: the
/// first screen, the screenshot guide, Home, the list's sort buttons, the add sheet's won prices and Insights'
/// comparison. Each state is kept as a screenshot attachment for a native reader.
@MainActor
final class KoreanLanguageUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// An iPhone set to Korean in Korea, paying in won, with no language chosen in the app.
    private let korean = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR", "-selected_currency", "KRW", "-app_language", "system"]

    private func keep(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheFirstScreenAndHomeAreInKorean() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-state"] + korean
        app.launch()

        // The first screen: the guess, in Korean, on a track that runs to about $400 in won.
        let guess = app.buttons["getStartedButton"]
        XCTAssertTrue(guess.waitForExistence(timeout: 12), "the first screen asks for a guess")
        XCTAssertEqual(guess.label, "이 정도예요")
        XCTAssertTrue(app.staticTexts["구독에 매달 얼마를 쓰는 것 같나요?"].exists)
        XCTAssertTrue(app.staticTexts["그냥 짐작해 보세요. 찾아보지 말고요."].exists)
        XCTAssertTrue(app.staticTexts["₩400,000+"].exists, "the won's track ends near $400, not at ₩40,000")
        keep("ko 01 guess", app)

        // The tally leads with the screenshot, and its guide says Apple's way there in Apple's Korean words.
        let screenshot = app.buttons["firstRunScreenshotImportButton"]
        XCTAssertTrue(guess.tap(until: screenshot.exists), "the tally opens")
        XCTAssertTrue(app.staticTexts["이제 결제하는 구독을 추가하세요."].exists)
        XCTAssertTrue(app.staticTexts["또는 탭해서 고르세요"].exists)
        keep("ko 02 tally", app)
        let openApple = app.buttons["openAppleSubscriptionsButton"]
        XCTAssertTrue(screenshot.tap(until: openApple.exists, within: 8), "the guide opens")
        XCTAssertTrue(app.staticTexts["1단계: Apple 구독 목록 열기"].exists)
        XCTAssertTrue(app.staticTexts["또는 설정을 열고 사용자 이름을 탭한 다음 '구독'을 탭하세요."].exists)
        XCTAssertTrue(app.staticTexts["측면 버튼과 음량 높이기 버튼을 동시에 누르세요."].exists, "this simulator has no Home button")
        keep("ko 03 screenshot guide", app)

        // Home: the tabs and the day's headings in Korean.
        let home = XCUIApplication()
        home.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-tab=0"] + korean
        home.launch()
        let insights = home.tab("tabAnalysis")
        XCTAssertTrue(insights.waitForExistence(timeout: 12))
        XCTAssertEqual(home.tab("tabHome").label, "홈")
        XCTAssertEqual(home.tab("tabSubscriptions").label, "구독")
        XCTAssertEqual(insights.label, "분석")
        XCTAssertEqual(home.tab("tabProfile").label, "프로필")
        XCTAssertTrue(home.staticTexts["결제 예정"].waitForExistence(timeout: 5), "Home's list of what charges next")
        XCTAssertTrue(home.staticTexts["구독 7개"].exists, "the count under the total: one form, the counter after the noun")
        keep("ko 04 home", home)
    }

    /// The list's sort buttons, the add sheet's plans in won, and Insights' comparison with others, in Korean.
    func testTheListTheAddSheetAndInsightsAreInKorean() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-pro", "--demo-currency=KRW"] + korean
        app.launch()
        let tab = app.tab("tabSubscriptions")
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        XCTAssertTrue(tab.tap(until: tab.isSelected), "the list's tab opens")
        for name in ["이름순", "결제 주기별", "카테고리별", "금액순"] {
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5), "the sort button \(name)")
        }
        keep("ko 05 subscriptions", app)

        // Netflix from the catalog: its Korean plans in won, each with its period first ("월 ₩13,500").
        let open = app.buttons["addSubscriptionButton"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let search = app.textFields["catalogSearchField"]
        XCTAssertTrue(open.tap(until: search.exists), "the catalog opens")
        keep("ko 06 catalog", app)
        XCTAssertTrue(search.tap(until: app.keyboards.firstMatch.exists))
        search.typeText("Netflix")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Netflix")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Netflix is found")
        let amount = app.textFields["tierAmountField"]
        XCTAssertTrue(row.tap(until: amount.exists, within: 8), "its sheet opens")
        XCTAssertTrue(app.buttons["통화, KRW"].waitForExistence(timeout: 5), "the sheet is in won")
        let standard = app.buttons["planChoice_1"]
        XCTAssertTrue(standard.waitForExistence(timeout: 5), "the plans are offered")
        XCTAssertTrue(standard.label.contains("월 ₩13,500"), standard.label)
        XCTAssertFalse(standard.label.contains("₩13,500.00"), "won has no decimals")
        // Netflix Korea's own names for its plans (help.netflix.com/ko/node/24926/kr), not the English ones.
        XCTAssertTrue(app.buttons["planChoice_0"].label.hasPrefix("광고형 스탠다드"), app.buttons["planChoice_0"].label)
        XCTAssertTrue(standard.label.hasPrefix("스탠다드"), standard.label)
        XCTAssertTrue(app.buttons["planChoice_2"].label.hasPrefix("프리미엄"), app.buttons["planChoice_2"].label)
        XCTAssertFalse(standard.label.contains("Standard"), standard.label)
        keep("ko 07 add sheet in won", app)
        XCTAssertTrue(standard.tap(until: (amount.value as? String) == "13500"), "tapping a plan fills its price")
        keep("ko 08 add sheet plan picked", app)

        // Insights, with the comparison with others.
        let insights = XCUIApplication()
        insights.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-tab=2", "--demo-benchmark"] + korean
        insights.launch()
        XCTAssertTrue(insights.staticTexts["분석"].waitForExistence(timeout: 12))
        keep("ko 09 insights", insights)
        let compared = insights.staticTexts["다른 사람들과 비교"]
        for _ in 0..<8 where !compared.isHittable { insights.swipeUp() }
        XCTAssertTrue(compared.isHittable, "Insights compares with others")
        keep("ko 10 insights compared", insights)
    }
}
