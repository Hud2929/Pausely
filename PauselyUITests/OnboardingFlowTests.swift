import XCTest

/// A first launch: guess, tally and reveal, then Keep my list leads to the age check and sign-up.
@MainActor
final class OnboardingFlowTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-state", "-AppleLanguages", "(en)"]
        app.launch()
    }

    /// Waits until the element can be tapped (onboarding sits under the splash screen at first).
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let hittable = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: element)
        return XCTWaiter.wait(for: [hittable], timeout: timeout) == .completed
    }

    func testGuessTallyRevealThenAccount() {
        let guess = app.buttons["getStartedButton"]
        XCTAssertTrue(waitUntilHittable(guess), "the first screen asks for a guess")
        XCTAssertTrue(app.staticTexts["What do you think you pay for subscriptions each month?"].exists)
        // Two services with one plan each in US dollars: a tap puts each on the slip at its price
        // (Netflix lists three plans, so a tap on it asks which).
        let spotify = app.buttons["Spotify"]
        XCTAssertTrue(guess.tap(until: spotify.exists), "the tally offers common services")
        XCTAssertFalse(app.buttons["showTotalButton"].exists, "no total to show while the slip is empty")
        let appleMusic = app.buttons["Apple Music"]
        XCTAssertTrue(spotify.tap(until: spotify.isSelected), "a tapped service is ticked")
        XCTAssertTrue(appleMusic.tap(until: appleMusic.isSelected), "and so is the next")

        let showTotal = app.buttons["showTotalButton"]
        XCTAssertTrue(waitUntilHittable(showTotal, timeout: 5))
        let keep = app.buttons["keepListButton"]
        XCTAssertTrue(showTotal.tap(until: keep.exists, within: 8), "the reveal offers to keep the list")
        XCTAssertTrue(waitUntilHittable(keep, timeout: 8))
        for name in ["Spotify", "Apple Music"] {
            let line = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 5), "\(name) is printed on the slip")
        }
        // Keeping the list leads to creating an account, which starts with the age check (16+)
        // on a device that has not answered it yet, and with the form on one that has.
        let ageCheck = app.buttons["ageGateContinueButton"]
        let form = app.buttons["createAccountButton"]
        XCTAssertTrue(keep.tap(until: ageCheck.exists || form.exists, within: 10),
                      "Keep my list should lead to the age check and sign-up")

        // Leaving it puts the person back on their own total: the list they made is still there.
        let leave = ageCheck.exists ? app.buttons["ageGateCancelButton"] : app.buttons["cancelButton"]
        XCTAssertTrue(waitUntilHittable(leave, timeout: 5))
        XCTAssertTrue(leave.tap(until: keep.isHittable, within: 8), "closing the account step returns to the total")
        let spotify2 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Spotify")).firstMatch
        XCTAssertTrue(spotify2.exists, "with the list still on it")

        // And the button works a second time.
        XCTAssertTrue(keep.tap(until: ageCheck.exists || form.exists, within: 10),
                      "Keep my list opens the account step again")
    }

    func testSignInSkipsTheTally() {
        let signIn = app.buttons["firstRunSignIn"]
        XCTAssertTrue(waitUntilHittable(signIn))
        XCTAssertTrue(signIn.tap(until: app.buttons["signInButton"].exists, within: 10), "Sign in opens the sign-in screen")
        XCTAssertFalse(app.sliders["guessSlider"].exists, "the guess screen is gone")
    }

    func testSignUpAndSignInPasswordToggleShowsAndHidesTypedPassword() {
        for (mode, fieldID) in [("signup", "passwordTextField"), ("signin", "signInPasswordTextField")] {
            let authApp = XCUIApplication()
            authApp.launchArguments = ["--uitesting", "--demo-auth=\(mode)", "-AppleLanguages", "(en)"]
            authApp.launch()

            let secureField = authApp.secureTextFields[fieldID]
            XCTAssertTrue(secureField.waitForExistence(timeout: 10), "\(mode): starts hidden as secure field")
            XCTAssertTrue(secureField.tap(until: (secureField.value(forKey: "hasKeyboardFocus") as? Bool) == true, within: 4),
                          "\(mode): password field takes keyboard focus")

            // On a new-password box iOS may offer "Use Strong Password?" over the keyboard, swallowing keys until closed.
            let offered = authApp.buttons["GenerateStrongPasswordButton"]
            if mode == "signup", offered.waitForExistence(timeout: 3) {
                let close = authApp.buttons["xmark"].firstMatch
                XCTAssertTrue(close.tap(until: !offered.exists, within: 4), "\(mode): closes Strong Password sheet")
                XCTAssertTrue(secureField.tap(until: (secureField.value(forKey: "hasKeyboardFocus") as? Bool) == true, within: 4),
                              "\(mode): regains keyboard focus after closing sheet")
            }

            secureField.typeText("Pausely1!")

            let toggle = authApp.buttons["\(fieldID)Toggle"]
            XCTAssertTrue(toggle.exists, "\(mode): show/hide toggle exists")
            XCTAssertEqual(toggle.label, "Show password")

            let plainField = authApp.textFields[fieldID]
            XCTAssertTrue(toggle.tap(until: plainField.exists, within: 5), "\(mode): toggling reveals plain text field")
            XCTAssertEqual(plainField.value as? String, "Pausely1!", "\(mode): revealed password matches typed text")
            XCTAssertEqual(toggle.label, "Hide password")

            // Typing while revealed appends directly to the visible password.
            if (plainField.value(forKey: "hasKeyboardFocus") as? Bool) != true {
                XCTAssertTrue(plainField.tap(until: (plainField.value(forKey: "hasKeyboardFocus") as? Bool) == true, within: 4))
            }
            plainField.typeText("2")
            XCTAssertEqual(plainField.value as? String, "Pausely1!2", "\(mode): typing while revealed updates password")

            XCTAssertTrue(toggle.tap(until: secureField.exists, within: 5), "\(mode): toggling again hides password")
            XCTAssertFalse(plainField.exists, "\(mode): plain text field is removed when hidden")
            XCTAssertEqual(toggle.label, "Show password")

            // Typing while hidden again must append instead of wiping the existing password.
            secureField.typeText("3")

            XCTAssertTrue(toggle.tap(until: plainField.exists, within: 5), "\(mode): revealing again keeps full password")
            XCTAssertEqual(plainField.value as? String, "Pausely1!23", "\(mode): password survives hide/show round-trip and continued typing")
            authApp.terminate()
        }
    }
}
