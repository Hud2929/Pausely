import Foundation

/// Hex values for every colour in the Luxury Noir system. `InkPaperContrastTests` checks each
/// text/background pair against WCAG AA, so a change here that makes text unreadable fails the tests.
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
}
