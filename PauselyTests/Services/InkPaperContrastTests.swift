import SwiftUI
import XCTest
@testable import Pausely

/// Every text/background pair in the Ink and Paper system must be readable (WCAG AA: 4.5 for text,
/// 3 for symbols and large numbers). A palette change that breaks one fails here.
final class InkPaperContrastTests: XCTestCase {

    func testContrastMathMatchesKnownValues() {
        XCTAssertEqual(Contrast.ratio("#000000", "#FFFFFF"), 21, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio("#FFFFFF", "#FFFFFF"), 1, accuracy: 0.001)
        // WebAIM's reference pair.
        XCTAssertEqual(Contrast.ratio("#0000FF", "#FFFFFF"), 8.59, accuracy: 0.01)
        // Alpha compositing over an opaque surface.
        XCTAssertEqual(Contrast.ratio("#000000", Contrast.over("#FFFFFF", alpha: 1, background: "#000000")), 21, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio("#000000", Contrast.over("#FFFFFF", alpha: 0, background: "#000000")), 1, accuracy: 0.001)
        XCTAssertEqual(Contrast.ratio("#000000", Contrast.over("#FFFFFF", alpha: 0.5, background: "#000000")), 5.28, accuracy: 0.01)
    }

    func testTextOnInkMeetsAA() {
        for mode in ModePalette.all {
            for background in mode.surfaces {
                for text in [mode.text, mode.textMuted, mode.textFaint, mode.gold,
                             mode.kept, mode.decide, mode.due, mode.paused] {
                    XCTAssertGreaterThanOrEqual(Contrast.ratio(text, background), 4.5, "\(mode.name): \(text) on \(background)")
                }
            }
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.text, mode.oliveShadow), 4.5, "\(mode.name): text on olive shadow")
        }
    }

    /// Accent text on a chip (`oliveShadow` at 65% over each of the three surfaces) must meet AA in both modes.
    func testAccentOnChipMeetsAA() {
        for mode in ModePalette.all {
            for surface in mode.surfaces {
                let chip = Contrast.over(mode.oliveShadow, alpha: 0.65, background: surface)
                XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.gold, chip), 4.5,
                                            "\(mode.name): \(mode.gold) on oliveShadow@65% over \(surface)")
            }
        }
    }

    /// A field's hint. The system's placeholder grey, as it was drawn in every empty field of the
    /// English tour of 2026-11-16, is not readable; the colour `Hint` draws is, on each surface a
    /// field sits on.
    func testAFieldsHintCanBeReadWhereTheSystemsGreyCouldNot() {
        XCTAssertLessThan(Contrast.ratio("#55565B", Palette.inkRaised), 3, "the system's grey on a raised tile, as captured")
        XCTAssertLessThan(Contrast.ratio("#4D4E52", Palette.ink), 3, "the system's grey on ink, as captured")
        for mode in ModePalette.all {
            for surface in mode.surfaces {
                XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.textFaint, surface), 4.5, "\(mode.name): a hint on \(surface)")
            }
            // And it is still plainly not what the person typed.
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.text, mode.inkRaised) / Contrast.ratio(mode.textFaint, mode.inkRaised), 2,
                                        "\(mode.name): typed text distinct from hint")
        }
    }

    /// An empty field is shown by its edge and nothing else, so the edge has to be seen (WCAG
    /// 1.4.11: 3 to 1 against what is beside it), and the field being typed in has to be told
    /// from the others. It was a hairline: white at 8% on a raised tile, about 1.3 to 1.
    func testAnEmptyFieldCanBeFoundAndTheOneBeingTypedInToldApart() {
        // The hairline it replaces, as it was drawn on a raised tile over ink.
        XCTAssertLessThan(Contrast.ratio("#282A2D", Palette.ink), 1.5)
        for mode in ModePalette.all {
            for surface in mode.surfaces {
                XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.fieldEdge, surface), 3, "\(mode.name): a field's edge on \(surface)")
            }
            // Typed in: the text colour, three times brighter (or darker in light mode) again.
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.text, mode.fieldEdge), 3, "\(mode.name): focused field distinct from empty")
            // And an edge stays quieter than any words on the screen.
            XCTAssertLessThan(Contrast.ratio(mode.fieldEdge, mode.ink), Contrast.ratio(mode.textFaint, mode.ink),
                              "\(mode.name): field edge quieter than hint text")
        }
    }

    func testTextOnPaperMeetsAA() {
        for mode in ModePalette.all {
            for background in [mode.paper, mode.paperShade] {
                for text in [mode.paperInk, mode.paperMuted, mode.paperKept, mode.paperDue] {
                    XCTAssertGreaterThanOrEqual(Contrast.ratio(text, background), 4.5, "\(mode.name): \(text) on \(background)")
                }
            }
        }
    }

    func testButtonLabelsMeetAA() {
        for mode in ModePalette.all {
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.ink, mode.gold), 4.5, "\(mode.name): main")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.paperInk, mode.paper), 4.5, "\(mode.name): slip")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.ink, mode.kept), 4.5, "\(mode.name): keep")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.ink, mode.due), 4.5, "\(mode.name): destructive")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.paper, mode.paperInk), 4.5, "\(mode.name): on paper")
        }
    }

    func testStateMarksAreVisibleOnInkAndPaperIsDistinctFromInk() {
        for mode in ModePalette.all {
            for state in [mode.kept, mode.decide, mode.due, mode.paused] {
                XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.ink, state), 3, "\(mode.name): symbol on \(state)")
            }
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.paper, mode.ink), 12, "\(mode.name): slip distinct from page")
        }
    }

    func testMintIsNotUsedForTextOnPaper() {
        // The reason `paperKept` / `paperKeptLight` exist: the page's kept colour is unreadable on the
        // slip (mint on off-white in dark mode, forest green on the black card in light mode).
        for mode in ModePalette.all {
            XCTAssertLessThan(Contrast.ratio(mode.kept, mode.paper), 3, "\(mode.name): page kept on slip")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(mode.paperKept, mode.paper), 4.5, "\(mode.name): slip kept on slip")
        }
    }

    func testEveryStateHasItsOwnSymbol() {
        let symbols = [MoneyState.kept, .decide, .due, .paused].map(\.symbol)
        XCTAssertEqual(Set(symbols).count, 4)
    }

    /// Hairlines and tracks cannot wash out in the light look: `oliveShadowLight` at 65% was 1.16 to 1
    /// on ivory, so light `line` and `track` draw from `fieldEdgeLight` (1.48+ and 1.67+ to 1).
    @MainActor
    func testLightHairlineAndTrackRemainVisible() {
        // What washed out before the fix.
        XCTAssertLessThan(Contrast.ratio(Contrast.over(Palette.oliveShadowLight, alpha: 0.65, background: Palette.inkLight), Palette.inkLight), 1.2)

        func resolved(_ color: Color, in scheme: ColorScheme) -> (rgb: Contrast.RGB, alpha: Double) {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let r = color.resolve(in: environment)
            return (Contrast.RGB(r: Double(r.red), g: Double(r.green), b: Double(r.blue)), Double(r.opacity))
        }

        let lightLine = resolved(Color.line, in: .light)
        let lineOnPage = Contrast.over(lightLine.rgb, alpha: lightLine.alpha, background: Palette.inkLight)
        let lineOnCard = Contrast.over(lightLine.rgb, alpha: lightLine.alpha, background: Palette.inkRaisedLight)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(lineOnPage, Palette.inkLight), 1.4, "light hairline on page")
        XCTAssertGreaterThanOrEqual(Contrast.ratio(lineOnCard, Palette.inkRaisedLight), 1.4, "light hairline on card")

        let lightTrack = resolved(Color.track, in: .light)
        let trackOnPage = Contrast.over(lightTrack.rgb, alpha: lightTrack.alpha, background: Palette.inkLight)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(trackOnPage, Palette.inkLight), 1.6, "light track on page")

        // Dark hairline and track keep their existing visibility too.
        let darkLine = resolved(Color.line, in: .dark)
        let darkTrack = resolved(Color.track, in: .dark)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(Contrast.over(darkLine.rgb, alpha: darkLine.alpha, background: Palette.ink), Palette.ink), 1.3, "dark hairline on page")
        XCTAssertGreaterThanOrEqual(Contrast.ratio(Contrast.over(darkTrack.rgb, alpha: darkTrack.alpha, background: Palette.ink), Palette.ink), 1.6, "dark track on page")
    }
}

private struct ModePalette {
    let name: String
    let ink, inkRaised, inkLifted, oliveShadow, gold: String
    let paper, paperShade, paperInk, paperMuted, paperKept, paperDue: String
    let text, textMuted, textFaint, fieldEdge: String
    let kept, decide, due, paused: String

    var surfaces: [String] { [ink, inkRaised, inkLifted] }

    static let all: [ModePalette] = [.dark, .light]

    static let dark = ModePalette(
        name: "dark",
        ink: Palette.ink, inkRaised: Palette.inkRaised, inkLifted: Palette.inkLifted,
        oliveShadow: Palette.oliveShadow, gold: Palette.gold,
        paper: Palette.paper, paperShade: Palette.paperShade, paperInk: Palette.paperInk,
        paperMuted: Palette.paperMuted, paperKept: Palette.paperKept, paperDue: Palette.paperDue,
        text: Palette.text, textMuted: Palette.textMuted, textFaint: Palette.textFaint,
        fieldEdge: Palette.fieldEdge,
        kept: Palette.kept, decide: Palette.decide, due: Palette.due, paused: Palette.paused
    )

    static let light = ModePalette(
        name: "light",
        ink: Palette.inkLight, inkRaised: Palette.inkRaisedLight, inkLifted: Palette.inkLiftedLight,
        oliveShadow: Palette.oliveShadowLight, gold: Palette.goldLight,
        paper: Palette.paperLight, paperShade: Palette.paperShadeLight, paperInk: Palette.paperInkLight,
        paperMuted: Palette.paperMutedLight, paperKept: Palette.paperKeptLight, paperDue: Palette.paperDueLight,
        text: Palette.textLight, textMuted: Palette.textMutedLight, textFaint: Palette.textFaintLight,
        fieldEdge: Palette.fieldEdgeLight,
        kept: Palette.keptLight, decide: Palette.decideLight, due: Palette.dueLight, paused: Palette.pausedLight
    )
}

/// WCAG 2 contrast, worked out here because only these tests need it.
private enum Contrast {
    struct RGB { let r, g, b: Double }

    /// WCAG 2 contrast ratio between two "#RRGGBB" colours.
    static func ratio(_ a: String, _ b: String) -> Double {
        ratio(rgb(a), rgb(b))
    }

    static func ratio(_ a: String, _ b: RGB) -> Double {
        ratio(rgb(a), b)
    }

    static func ratio(_ a: RGB, _ b: String) -> Double {
        ratio(a, rgb(b))
    }

    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// sRGB alpha compositing of `foreground` at `alpha` over opaque `background`.
    static func over(_ foreground: String, alpha: Double, background: String) -> RGB {
        over(rgb(foreground), alpha: alpha, background: background)
    }

    static func over(_ foreground: RGB, alpha: Double, background: String) -> RGB {
        let bg = rgb(background)
        return RGB(
            r: foreground.r * alpha + bg.r * (1 - alpha),
            g: foreground.g * alpha + bg.g * (1 - alpha),
            b: foreground.b * alpha + bg.b * (1 - alpha)
        )
    }

    static func rgb(_ hex: String) -> RGB {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&value)
        return RGB(
            r: Double((value >> 16) & 0xFF) / 255,
            g: Double((value >> 8) & 0xFF) / 255,
            b: Double(value & 0xFF) / 255
        )
    }

    static func luminance(_ color: RGB) -> Double {
        let linear = [color.r, color.g, color.b].map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
