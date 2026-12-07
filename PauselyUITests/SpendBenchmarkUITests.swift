import XCTest

/// Insights' "Compared with others", with the made-up distribution `--demo-benchmark` puts in place of
/// the server's answer (120+ people; half pay less than $66 a month, 8 in 10 less than $124 and 9 in
/// 10 less than $168). The demo list charges $147.92 a month, so it is past the 80th percentile.
@MainActor
final class SpendBenchmarkUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testInsightsSaysWhereTheMonthFallsAmongOtherPeople() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--demo-mode", "--fresh-demo-data", "--demo-tab=2", "--demo-benchmark",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-selected_currency", "USD"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Insights"].waitForExistence(timeout: 20), "Insights is open")
        let section = app.descendants(matching: .any)["spendBenchmark"].firstMatch
        for _ in 0..<12 where !(section.exists && section.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(section.waitForExistence(timeout: 5) && section.isHittable, "the section is on the page")
        XCTAssertTrue(app.staticTexts["Compared with others"].exists, "under its heading")

        let label = section.label
        XCTAssertTrue(label.hasPrefix("You spend more each month than about 8 in 10 people using Pausely."), label)
        XCTAssertTrue(label.contains("The typical person using Pausely spends about $66 a month."), label)
        XCTAssertTrue(label.contains("Compared on this iPhone with anonymous totals from 120+ people who keep their list in a Pausely account."), label)
        XCTAssertTrue(label.contains("Worked out "), label)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "insights-spend-benchmark"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
