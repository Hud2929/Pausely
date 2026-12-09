import Foundation

/// Hex values for every colour in the Luxury Noir system. `InkPaperContrastTests` checks each
/// text/background pair against WCAG AA, so a change here that makes text unreadable fails the tests.
///
/// Each colour has a light-appearance twin named after it with `Light` on the end (`ink` and
/// `inkLight`). The dark values are the app as it has always looked; the light ones are its light
/// look, chosen in Profile → Appearance. Keep every value on one line of the form
/// `static let name = "#RRGGBB"`: the Android app's generator reads only that form.
enum Palette {
    /// Jet Black: main ground across screens, widgets, and launch screen.
    static let ink = "#0C0C0C"
    /// Warm Olive-Noir surface for raised cards, fields, and grouped rows.
    static let inkRaised = "#181713"
    /// Lifted Olive-Noir surface for pressed states and secondary tiles.
    static let inkLifted = "#25241D"
    /// Olive Shadow: warm bronze-olive fill for badges, chips, subtle surfaces, and borders.
    static let oliveShadow = "#3D3B30"
    /// Soft Gold: primary Luxury Noir accent (primary actions, active tab, selected pills, Pro mark).
    static let gold = "#BFA15A"
    /// Off White paper for Verdict slips, Savings Receipt, and share cards.
    static let paper = "#F5F5F5"
    static let paperShade = "#E8E6DF"
    static let paperInk = "#0C0C0C"
    static let paperMuted = "#59574B"
    static let paperKept = "#0B6245"
    static let paperDue = "#A3271C"
    /// Off White primary text.
    static let text = "#F5F5F5"
    static let textMuted = "#C8C3B3"
    static let textFaint = "#A39F8F"
    /// The edge of a field waiting to be typed in: 3 to 1 or more on every ink surface.
    static let fieldEdge = "#7D7968"
    static let kept = "#34D399"
    static let decide = "#E4B653"
    static let due = "#F26B5E"
    static let paused = "#7CB7F0"

    // MARK: Light appearance

    /// Warm ivory: the ground of every screen in the light look.
    static let inkLight = "#FAF7F0"
    /// White: raised cards, fields and grouped rows on ivory.
    static let inkRaisedLight = "#FFFFFF"
    /// Pressed states and secondary tiles on ivory.
    static let inkLiftedLight = "#EFECE4"
    /// Warm stone for badges, chips, subtle surfaces and borders.
    static let oliveShadowLight = "#E3DDD1"
    /// Royal Sapphire: the light look's accent, where the dark look has Soft Gold.
    static let goldLight = "#1B3E9E"
    /// Near-black primary text on ivory.
    static let textLight = "#12110E"
    static let textMutedLight = "#524E45"
    static let textFaintLight = "#6A6559"
    /// The edge of a field waiting to be typed in: 3 to 1 or more on every light surface.
    static let fieldEdgeLight = "#868073"
    static let keptLight = "#066D4B"
    static let decideLight = "#B34700"
    static let dueLight = "#C8281E"
    static let pausedLight = "#1B6878"
    /// On the light look a slip is printed on black card, so it still stands out from the page.
    static let paperLight = "#141310"
    static let paperShadeLight = "#26241E"
    static let paperInkLight = "#FAF7F0"
    static let paperMutedLight = "#C8C3B3"
    static let paperKeptLight = "#34D399"
    static let paperDueLight = "#F26B5E"
}
