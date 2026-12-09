import SwiftUI
import UIKit
import XCTest
@testable import Pausely

/// The light look beside the dark one. Every colour has both values, and the dark one is exactly the
/// colour the app drew before there was a light look; the choice reaches UIKit through the scene; and the
/// pictures the app shares look the same whichever look is chosen.
@MainActor
final class AppearanceTests: XCTestCase {

    // MARK: - Colours

    private func environment(_ scheme: ColorScheme) -> EnvironmentValues {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        return environment
    }

    /// "#RRGGBB" of a colour as SwiftUI resolves it in that colour scheme.
    private func hex(_ color: Color, _ scheme: ColorScheme) -> String {
        let resolved = color.resolve(in: environment(scheme))
        return Self.hex(Double(resolved.red), Double(resolved.green), Double(resolved.blue))
    }

    private func opacity(_ color: Color, _ scheme: ColorScheme) -> Double {
        Double(color.resolve(in: environment(scheme)).opacity)
    }

    private static func hex(_ red: Double, _ green: Double, _ blue: Double) -> String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    /// "#RRGGBB" of a UIKit colour in that interface style.
    private static func hex(_ color: UIColor?, _ style: UIUserInterfaceStyle) throws -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        let resolved = try XCTUnwrap(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        XCTAssertTrue(resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        return hex(red, green, blue)
    }

    private static let tokens: [(name: String, color: Color, light: String, dark: String)] = [
        ("ink", .ink, Palette.inkLight, Palette.ink),
        ("inkRaised", .inkRaised, Palette.inkRaisedLight, Palette.inkRaised),
        ("inkLifted", .inkLifted, Palette.inkLiftedLight, Palette.inkLifted),
        ("oliveShadow", .oliveShadow, Palette.oliveShadowLight, Palette.oliveShadow),
        ("gold", .gold, Palette.goldLight, Palette.gold),
        ("fieldEdge", .fieldEdge, Palette.fieldEdgeLight, Palette.fieldEdge),
        ("paper", .paper, Palette.paperLight, Palette.paper),
        ("paperShade", .paperShade, Palette.paperShadeLight, Palette.paperShade),
        ("paperInk", .paperInk, Palette.paperInkLight, Palette.paperInk),
        ("paperMuted", .paperMuted, Palette.paperMutedLight, Palette.paperMuted),
        ("paperKept", .paperKept, Palette.paperKeptLight, Palette.paperKept),
        ("paperDue", .paperDue, Palette.paperDueLight, Palette.paperDue),
        ("inkText", .inkText, Palette.textLight, Palette.text),
        ("inkTextMuted", .inkTextMuted, Palette.textMutedLight, Palette.textMuted),
        ("inkTextFaint", .inkTextFaint, Palette.textFaintLight, Palette.textFaint),
        ("kept", .kept, Palette.keptLight, Palette.kept),
        ("decide", .decide, Palette.decideLight, Palette.decide),
        ("due", .due, Palette.dueLight, Palette.due),
        ("paused", .paused, Palette.pausedLight, Palette.paused),
    ]

    func testEveryColourHasItsLightAndItsDarkValue() {
        for token in Self.tokens {
            XCTAssertEqual(hex(token.color, .light), token.light, "\(token.name) in the light look")
            XCTAssertEqual(hex(token.color, .dark), token.dark, "\(token.name) in the dark look")
        }
        // Every colour changes with the look: one left out would stay dark on the light look.
        let alike = Self.tokens.filter { $0.light == $0.dark }.map(\.name)
        XCTAssertEqual(alike, [])
    }

    /// The dark look is the app as it was before the light look: the values it drew, written out here,
    /// so a change to the palette's dark side (or to a token) fails.
    func testTheDarkLookIsTheColoursTheAppAlwaysHad() {
        let before: [(Color, String)] = [
            (.ink, "#0C0C0C"), (.inkRaised, "#181713"), (.inkLifted, "#25241D"), (.oliveShadow, "#3D3B30"),
            (.gold, "#BFA15A"), (.fieldEdge, "#7D7968"), (.paper, "#F5F5F5"), (.paperShade, "#E8E6DF"),
            (.paperInk, "#0C0C0C"), (.paperMuted, "#59574B"), (.paperKept, "#0B6245"), (.paperDue, "#A3271C"),
            (.inkText, "#F5F5F5"), (.inkTextMuted, "#C8C3B3"), (.inkTextFaint, "#A39F8F"), (.kept, "#34D399"),
            (.decide, "#E4B653"), (.due, "#F26B5E"), (.paused, "#7CB7F0"),
        ]
        XCTAssertEqual(before.count, 19)
        for (index, (color, expected)) in before.enumerated() {
            XCTAssertEqual(hex(color, .dark), expected, Self.tokens[index].name)
            XCTAssertEqual(opacity(color, .dark), 1, accuracy: 0.001, Self.tokens[index].name)
        }
        for (name, color, expected, alpha) in [("line", Color.line, "#3D3B30", 0.65), ("track", Color.track, "#3D3B30", 0.9),
                                               ("outline", Color.outline, "#BFA15A", 0.45)] {
            XCTAssertEqual(hex(color, .dark), expected, name)
            XCTAssertEqual(opacity(color, .dark), alpha, accuracy: 0.002, name)
        }
        // Made for the light look, and the same as before on the dark one.
        for (name, color, expected, alpha) in [("filledControl", Color.filledControl, "#25241D", 1.0),
                                               ("spinnerOnOffButton", Color.spinnerOnOffButton, "#0C0C0C", 1.0),
                                               ("emblemOnPaper", Color.emblemOnPaper, "#BFA15A", 1.0),
                                               ("emblemTileOnPaper", Color.emblemTileOnPaper, "#3D3B30", 0.45),
                                               ("emblemEdgeOnPaper", Color.emblemEdgeOnPaper, "#BFA15A", 0.35),
                                               ("logoEdgeOnPaper", Color.logoEdgeOnPaper, "#3D3B30", 0.65)] {
            XCTAssertEqual(hex(color, .dark), expected, name)
            XCTAssertEqual(opacity(color, .dark), alpha, accuracy: 0.002, name)
        }
    }

    /// The colours drawn with an opacity follow the look. A hairline and a track need more on ivory than on
    /// ink: the light look draws them from the field edge's grey (warm stone at 65% was 1.16 to 1 on ivory).
    func testTheColoursWithAnOpacityFollowTheLook() {
        for (name, color, light, lightAlpha, dark, darkAlpha) in [
            ("line", Color.line, Palette.fieldEdgeLight, 0.35, Palette.oliveShadow, 0.65),
            ("track", Color.track, Palette.fieldEdgeLight, 0.45, Palette.oliveShadow, 0.9),
            ("outline", Color.outline, Palette.goldLight, 0.45, Palette.gold, 0.45),
        ] {
            XCTAssertEqual(hex(color, .light), light, "\(name), light")
            XCTAssertEqual(opacity(color, .light), lightAlpha, accuracy: 0.002, "\(name), light")
            XCTAssertEqual(hex(color, .dark), dark, "\(name), dark")
            XCTAssertEqual(opacity(color, .dark), darkAlpha, accuracy: 0.002, "\(name), dark")
        }
    }

    /// The fills the system draws its own white label on, and a spinner on an off button, are legible on the
    /// light look: the light values are the muted text's dark grey.
    func testTheLightLooksControlsCanBeRead() {
        XCTAssertEqual(hex(.filledControl, .light), Palette.textMutedLight, "behind a swipe action's white label")
        XCTAssertEqual(hex(.spinnerOnOffButton, .light), Palette.textMutedLight, "a spinner on an off button")
        XCTAssertEqual(hex(.emblemOnPaper, .light), Palette.paperInkLight, "a category's symbol on a slip")
        XCTAssertEqual(hex(.emblemTileOnPaper, .light), Palette.paperShadeLight)
        XCTAssertEqual(hex(.logoEdgeOnPaper, .light), Palette.paperShadeLight, "no bright border round a logo on black card")
    }

    /// UIKit's own colours (bars, switches, the typed-in field, the privacy cover) are built from the same pairs.
    func testUIKitsColoursFollowTheTraits() throws {
        let color = UIColor(light: Palette.inkLight, dark: Palette.ink, alpha: 0.92)
        XCTAssertEqual(try Self.hex(color, .light), Palette.inkLight)
        XCTAssertEqual(try Self.hex(color, .dark), Palette.ink)
        XCTAssertEqual(color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).cgColor.alpha, 0.92, accuracy: 0.001)

        let divider = UIColor(light: Palette.fieldEdgeLight, lightAlpha: 0.35, dark: Palette.oliveShadow, darkAlpha: 0.65)
        XCTAssertEqual(divider.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).cgColor.alpha, 0.35, accuracy: 0.001)
        XCTAssertEqual(divider.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).cgColor.alpha, 0.65, accuracy: 0.001)
    }

    /// The app switcher's cover follows the look; on the dark look it is exactly the cover it always was.
    func testThePrivacyCoverFollowsTheLookAndKeepsItsDarkColours() throws {
        let cover = PrivacyCover.makeCover(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let name = try XCTUnwrap(cover.subviews.compactMap { $0 as? UILabel }.first)
        XCTAssertEqual(name.text, "Pausely")
        XCTAssertEqual(try Self.hex(cover.backgroundColor, .light), Palette.inkLight)
        XCTAssertEqual(try Self.hex(name.textColor, .light), Palette.textLight)
        XCTAssertEqual(try Self.hex(cover.backgroundColor, .dark), "#0A0B0D")
        XCTAssertEqual(try Self.hex(name.textColor, .dark), "#F5F4F0")
    }

    /// A logo is the service's own picture: its tile is the same in both looks. A dark glyph on clear
    /// stays on off-white, and a light one on the dark look's lifted ink, so neither vanishes on the
    /// light look (black paper, ivory tiles). The app's own emblem and letter stand on the page's tile,
    /// and on a slip the light look prints the emblem in the slip's colours.
    func testALogosTileIsTheSameInBothLooks() {
        let darkGlyph = ServiceLogoView.tile(hasLogo: true, needsWhite: true, hasCategory: false)
        let otherLogo = ServiceLogoView.tile(hasLogo: true, needsWhite: false, hasCategory: true)
        for scheme in [ColorScheme.light, .dark] {
            XCTAssertEqual(hex(darkGlyph, scheme), Palette.paper, "behind a dark glyph, \(scheme)")
            XCTAssertEqual(hex(otherLogo, scheme), Palette.inkLifted, "behind a logo, \(scheme)")
            XCTAssertEqual(hex(ServiceLogoView.tile(hasLogo: true, needsWhite: false, hasCategory: false, onPaper: true), scheme),
                           Palette.inkLifted, "a logo on a slip, \(scheme)")
        }
        let letter = ServiceLogoView.tile(hasLogo: false, needsWhite: false, hasCategory: false)
        XCTAssertEqual(hex(letter, .light), Palette.inkLiftedLight)
        XCTAssertEqual(hex(letter, .dark), Palette.inkLifted)

        // A category's emblem: on the page's stone at 45%; on a slip, the slip's own shade in the light look.
        let emblem = ServiceLogoView.tile(hasLogo: false, needsWhite: false, hasCategory: true)
        XCTAssertEqual(hex(emblem, .light), Palette.oliveShadowLight)
        XCTAssertEqual(opacity(emblem, .light), 0.45, accuracy: 0.002)
        XCTAssertEqual(hex(emblem, .dark), Palette.oliveShadow)
        let emblemOnSlip = ServiceLogoView.tile(hasLogo: false, needsWhite: false, hasCategory: true, onPaper: true)
        XCTAssertEqual(hex(emblemOnSlip, .light), Palette.paperShadeLight)
        XCTAssertEqual(opacity(emblemOnSlip, .light), 1, accuracy: 0.002)
        XCTAssertEqual(hex(emblemOnSlip, .dark), Palette.oliveShadow, "the dark look as it was")
        XCTAssertEqual(opacity(emblemOnSlip, .dark), 0.45, accuracy: 0.002)

        // The edge: off a slip as it was; on a slip, the slip's shade in the light look and the page's in the dark.
        XCTAssertEqual(hex(ServiceLogoView.edge(isEmblem: false, onPaper: false), .light), Palette.fieldEdgeLight)
        XCTAssertEqual(hex(ServiceLogoView.edge(isEmblem: true, onPaper: false), .dark), Palette.gold)
        XCTAssertEqual(hex(ServiceLogoView.edge(isEmblem: false, onPaper: true), .light), Palette.paperShadeLight)
        XCTAssertEqual(hex(ServiceLogoView.edge(isEmblem: false, onPaper: true), .dark), Palette.oliveShadow)
        XCTAssertEqual(hex(ServiceLogoView.edge(isEmblem: true, onPaper: true), .dark), Palette.gold)

        // A category with no symbol (empty or spaces) shows the letter: on a slip the light look gives it the letter's
        // own tile, where the page's near-black text reads; the dark look draws the tile it always did.
        XCTAssertNil(ServiceLogoView.categorySymbol(for: "  "))
        let letterOnSlip = ServiceLogoView.tile(hasLogo: false, needsWhite: false, hasCategory: true, hasSymbol: false, onPaper: true)
        XCTAssertEqual(hex(letterOnSlip, .light), Palette.inkLiftedLight)
        XCTAssertEqual(opacity(letterOnSlip, .light), 1, accuracy: 0.002)
        XCTAssertEqual(hex(letterOnSlip, .dark), "#3D3B30")
        XCTAssertEqual(opacity(letterOnSlip, .dark), 0.45, accuracy: 0.002)
        let letterOnPage = ServiceLogoView.tile(hasLogo: false, needsWhite: false, hasCategory: true, hasSymbol: false)
        XCTAssertEqual(hex(letterOnPage, .dark), "#3D3B30", "off a slip, as it always was")
        XCTAssertEqual(opacity(letterOnPage, .dark), 0.45, accuracy: 0.002)
    }

    // MARK: - Pictures the app shares

    private func centrePixel(_ image: UIImage) throws -> String {
        let cg = try XCTUnwrap(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: -CGFloat(cg.width / 2), y: -CGFloat(cg.height / 2), width: CGFloat(cg.width), height: CGFloat(cg.height)))
            return true
        }
        XCTAssertTrue(drawn)
        return String(format: "#%02X%02X%02X", pixel[0], pixel[1], pixel[2])
    }

    /// A shared slip is ink around off-white paper whatever the look. `ImageRenderer` draws in a light
    /// colour scheme of its own, which would have printed the light look's colours.
    func testASharedPictureIsDrawnAsTheDarkLookDrawsIt() throws {
        func drawn(_ color: Color) throws -> String {
            try centrePixel(try XCTUnwrap(ImageRenderer(content: color.frame(width: 8, height: 8).inTheSharedLook()).uiImage))
        }
        XCTAssertEqual(try drawn(.ink), Palette.ink)
        XCTAssertEqual(try drawn(.paper), Palette.paper)
        XCTAssertEqual(try drawn(.paperInk), Palette.paperInk)

        // Unpinned, the renderer would have drawn the light look: this is what the pin is for.
        let unpinned = try XCTUnwrap(ImageRenderer(content: Color.ink.frame(width: 8, height: 8)).uiImage)
        XCTAssertEqual(try centrePixel(unpinned), Palette.inkLight)
    }

    /// Every picture the app draws to share is pinned to that look: the function that makes it, from its
    /// `static func` to a little past the renderer, asks for `inTheSharedLook()`.
    func testEverySharedPictureIsPinnedToTheSharedLook() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Pausely")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sources.path), "Sources aren't readable from this test run")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        var renderers = 0
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for range in source.ranges(of: "ImageRenderer(content:") {
                renderers += 1
                let before = source[..<range.lowerBound]
                let start = before.range(of: "static func", options: .backwards)?.lowerBound ?? before.startIndex
                let end = source.index(range.upperBound, offsetBy: 200, limitedBy: source.endIndex) ?? source.endIndex
                XCTAssertTrue(source[start..<end].contains(".inTheSharedLook()"), file.lastPathComponent)
            }
        }
        XCTAssertEqual(renderers, 4, "the year slip, the Savings Receipt, the first-run gap slip and the cancelled savings slip")
    }

    // MARK: - The setting

    func testTheSavedChoiceIsReadSafely() {
        XCTAssertEqual(AppAppearance.key, "app_appearance")
        XCTAssertEqual(AppAppearance(stored: nil), .system)
        XCTAssertEqual(AppAppearance(stored: "system"), .system)
        XCTAssertEqual(AppAppearance(stored: "light"), .light)
        XCTAssertEqual(AppAppearance(stored: "dark"), .dark)
        XCTAssertEqual(AppAppearance(stored: "Dark"), .system, "only the values the app writes")
        XCTAssertEqual(AppAppearance(stored: "sepia"), .system)
        XCTAssertEqual(AppAppearance.allCases, [.system, .light, .dark], "the order of the Appearance page")
        XCTAssertEqual(AppAppearance.system.interfaceStyle, .unspecified)
        XCTAssertEqual(AppAppearance.light.interfaceStyle, .light)
        XCTAssertEqual(AppAppearance.dark.interfaceStyle, .dark)
    }

    /// With no launch argument asking for a look (a unit test run has none), the saved choice is the look.
    func testTheSavedChoiceIsTheLookInEffect() {
        XCTAssertNil(LaunchFlag.value(of: "--demo-appearance"))
        XCTAssertEqual(AppAppearance.inEffect(stored: "light"), .light)
        XCTAssertEqual(AppAppearance.inEffect(stored: "dark"), .dark)
        XCTAssertEqual(AppAppearance.inEffect(stored: "system"), .system)
        XCTAssertEqual(AppAppearance.inEffect(stored: ""), .system, "nothing saved yet")
    }

    /// The choice is put on the scene's traits, so the windows (and with them sheets, alerts, the keyboard
    /// and the system's bars) follow it; the iPhone's own setting takes the override off again.
    func testTheChoiceReachesTheScenesWindows() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = try XCTUnwrap(scene.windows.first)
        let had = scene.traitOverrides.contains(UITraitUserInterfaceStyle.self) ? scene.traitOverrides.userInterfaceStyle : nil
        defer {
            if let had { scene.traitOverrides.userInterfaceStyle = had } else { SceneAppearance.apply(.system) }
        }

        SceneAppearance.apply(.light)
        window.updateTraitsIfNeeded()
        XCTAssertEqual(scene.traitOverrides.userInterfaceStyle, .light)
        XCTAssertEqual(window.traitCollection.userInterfaceStyle, .light)

        SceneAppearance.apply(.dark, to: scene)
        window.updateTraitsIfNeeded()
        XCTAssertEqual(window.traitCollection.userInterfaceStyle, .dark)

        SceneAppearance.apply(.system)
        XCTAssertFalse(scene.traitOverrides.contains(UITraitUserInterfaceStyle.self))
    }

    #if DEBUG
    /// Captures, tours and UI tests are dark unless they ask for a look, so no existing capture changes and
    /// the simulator's own setting never decides one by accident.
    func testALaunchForCapturesIsDarkUnlessItAsksForALook() {
        XCTAssertNil(DebugLaunchRouter.appearance(asked: nil, isDemoLaunch: false), "a plain launch follows the saved choice")
        XCTAssertEqual(DebugLaunchRouter.appearance(asked: nil, isDemoLaunch: true), .dark)
        XCTAssertEqual(DebugLaunchRouter.appearance(asked: "light", isDemoLaunch: true), .light)
        XCTAssertEqual(DebugLaunchRouter.appearance(asked: "dark", isDemoLaunch: true), .dark)
        XCTAssertEqual(DebugLaunchRouter.appearance(asked: "system", isDemoLaunch: true), .system, "the simulator's own setting, on purpose")
        XCTAssertEqual(DebugLaunchRouter.appearance(asked: "sepia", isDemoLaunch: true), .dark)
        XCTAssertEqual(DebugLaunchRouter.appearance(asked: "", isDemoLaunch: true), .dark, "a bare `--demo-appearance`")
    }
    #endif
}
