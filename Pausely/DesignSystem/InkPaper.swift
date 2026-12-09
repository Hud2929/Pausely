import SwiftUI
import UIKit

// MARK: - Ink and Paper
//
// The app is ink: near-black, quiet, typographic. Paper appears only where money is decided or
// proven (the verdict slip, the Savings Receipt, the share card). Mint means money kept and
// nothing else. Questions are set in a serif; proof is set in monospace.
// See REDESIGN_PLAN.md, section 3.
//
// Every colour has a dark value (the app as it has always looked) and a light one (Profile →
// Appearance → Light): ivory ground, Royal Sapphire where the dark look has Soft Gold, and paper
// printed on black card, so a slip still stands out from the page. The look follows the scene
// (`SceneAppearance`), so nothing below reads the colour scheme itself.

extension Color {
    /// The background of the app (Jet Black #0C0C0C; warm ivory in the light look).
    static let ink = Color(light: Palette.inkLight, dark: Palette.ink)
    /// The few remaining cards and grouped rows (warm Olive-Noir).
    static let inkRaised = Color(light: Palette.inkRaisedLight, dark: Palette.inkRaised)
    /// Controls that sit on a raised surface.
    static let inkLifted = Color(light: Palette.inkLiftedLight, dark: Palette.inkLifted)
    /// Olive Shadow (#3D3B30): warm luxury shadow for pills, cards, borders, and subtle highlights.
    static let oliveShadow = Color(light: Palette.oliveShadowLight, dark: Palette.oliveShadow)
    /// Soft Gold (#BFA15A): Luxury Noir accent for primary CTAs, active tabs, selected chips, and Pro marks.
    /// Royal Sapphire in the light look.
    static let gold = Color(light: Palette.goldLight, dark: Palette.gold)
    /// Hairlines, tinted warmly in Olive Shadow instead of cold grey. On ivory, warm stone at 65% was 1.16 to 1
    /// and the rows of a settings page ran together: the light look draws them from the field edge's grey.
    static let line = Color(light: Palette.fieldEdgeLight, lightOpacity: 0.35, dark: Palette.oliveShadow, darkOpacity: 0.65)
    /// The unfilled part of a bar or a time line, and the faint disc behind a small symbol.
    static let track = Color(light: Palette.fieldEdgeLight, lightOpacity: 0.45, dark: Palette.oliveShadow, darkOpacity: 0.9)
    /// The edge of a control that has no fill of its own: a quiet button, a chip, a round "+".
    static let outline = Color(light: Palette.goldLight, dark: Palette.gold).opacity(0.45)
    /// The edge of a field waiting to be typed in. With nothing in it the edge is all that shows
    /// where a field is, so it is solid and 3 to 1 or more against the page and against the
    /// field's own tile (it was a hairline at about 1.3 to 1). The field being typed in takes
    /// the text colour.
    static let fieldEdge = Color(light: Palette.fieldEdgeLight, dark: Palette.fieldEdge)

    /// Slip, receipt and share card. Warm, not white, so it doesn't glare on a dark screen. In the
    /// light look it is black card with light print, so it still stands out from the ivory page.
    static let paper = Color(light: Palette.paperLight, dark: Palette.paper)
    /// Folds, perforations and pressed states on paper.
    static let paperShade = Color(light: Palette.paperShadeLight, dark: Palette.paperShade)
    static let paperInk = Color(light: Palette.paperInkLight, dark: Palette.paperInk)
    static let paperMuted = Color(light: Palette.paperMutedLight, dark: Palette.paperMuted)
    /// Money kept, printed on paper (mint is unreadable on paper).
    static let paperKept = Color(light: Palette.paperKeptLight, dark: Palette.paperKept)
    static let paperDue = Color(light: Palette.paperDueLight, dark: Palette.paperDue)

    static let inkText = Color(light: Palette.textLight, dark: Palette.text)
    static let inkTextMuted = Color(light: Palette.textMutedLight, dark: Palette.textMuted)
    static let inkTextFaint = Color(light: Palette.textFaintLight, dark: Palette.textFaint)

    /// Money kept. Nothing else is mint.
    static let kept = Color(light: Palette.keptLight, dark: Palette.kept)
    /// A decision is waiting.
    static let decide = Color(light: Palette.decideLight, dark: Palette.decide)
    /// Charged today or tomorrow.
    static let due = Color(light: Palette.dueLight, dark: Palette.due)
    static let paused = Color(light: Palette.pausedLight, dark: Palette.paused)

    /// A service's logo is its own picture and looks the same in both appearances, so its tile does
    /// too: off-white behind a dark glyph on a clear background (as iOS draws such icons), and the dark
    /// look's lifted ink behind the rest. Tied to the page, a dark glyph vanished on the light look's
    /// black paper and a light one on its ivory tiles.
    static let logoTileForDarkGlyph = Color(hex: Palette.paper)
    static let logoTile = Color(hex: Palette.inkLifted)

    /// On a slip, a service with no logo: its category's symbol, its tile and the edge round any logo. The light
    /// look prints them in the slip's own colours (on its black card the page's colours were 1.85 to 1, and the
    /// page's hairline a bright border). The dark look keeps the page's, as it always had.
    static let emblemOnPaper = Color(light: Palette.paperInkLight, dark: Palette.gold)
    static let emblemTileOnPaper = Color(light: Palette.paperShadeLight, lightOpacity: 1, dark: Palette.oliveShadow, darkOpacity: 0.45)
    static let emblemEdgeOnPaper = Color(light: Palette.paperShadeLight, lightOpacity: 1, dark: Palette.gold, darkOpacity: 0.35)
    static let logoEdgeOnPaper = Color(light: Palette.paperShadeLight, lightOpacity: 1, dark: Palette.oliveShadow, darkOpacity: 0.65)
    /// A category with no symbol on a slip shows the letter, in the page's text: on the light look's lifted ivory.
    static let letterTileOnPaper = Color(light: Palette.inkLiftedLight, lightOpacity: 1, dark: Palette.oliveShadow, darkOpacity: 0.45)

    /// The fill of a control on which the system draws its own white label (a swipe action, the paste button).
    /// White on the light look's lifted ivory was 1.2 to 1; the dark look keeps its lifted ink.
    static let filledControl = Color(light: Palette.textMutedLight, dark: Palette.inkLifted)

    /// A spinner on a main button that is off while its work runs, where the fill is the lifted ink: the light
    /// look draws it as it draws an off button's words. The dark look keeps the colour it always had.
    static let spinnerOnOffButton = Color(light: Palette.textMutedLight, dark: Palette.paperInk)
}

// MARK: - State (colour is never the only signal)

/// What a subscription row is telling the reader. Each state has a colour and a symbol.
enum MoneyState {
    case kept, decide, due, paused

    var color: Color {
        switch self {
        case .kept: .kept
        case .decide: .decide
        case .due: .due
        case .paused: .paused
        }
    }

    var symbol: String {
        switch self {
        case .kept: "checkmark"
        case .decide: "questionmark"
        case .due: "exclamationmark"
        case .paused: "pause.fill"
        }
    }
}

// MARK: - Type

extension Font {
    /// Pausely asking out loud, and the one number a screen is about. New York; Arabic and
    /// Japanese fall back to the system face.
    static func question(_ style: Font.TextStyle = .title, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    /// The one number a screen is about, larger than any text style goes. Hand it a size that is
    /// already scaled (`@ScaledMetric(relativeTo: .largeTitle)`), so it grows with the reader's text
    /// size; a size written as a bare number would not.
    static func total(_ scaledSize: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: scaledSize, weight: weight, design: .serif)
    }

    /// Proof: receipt lines, amounts in a column, dates on a slip.
    static func proof(_ style: Font.TextStyle = .subheadline, weight: Font.Weight = .regular) -> Font {
        // A monospaced face pulls the letters of a joined script apart, so Arabic (and other
        // joined scripts) keep the system face with fixed-width digits. So does Korean: its words
        // are drawn in a Hangul face beside a space as wide as a typewriter's letter, and "12월 8일"
        // read as "12월  8일" (seen on the paywall's slip, 2026-12-06).
        if systemFaceLanguages.contains(L10n.locale.language.languageCode?.identifier ?? "") {
            return .system(style, design: .default, weight: weight).monospacedDigit()
        }
        return .system(style, design: .monospaced, weight: weight)
    }

    private static let systemFaceLanguages: Set<String> = ["ar", "fa", "ur", "ps", "ckb", "ko"]

    /// Whether `proof` is the monospaced face in the app's language (not for joined scripts).
    static var proofIsMonospaced: Bool {
        !systemFaceLanguages.contains(L10n.locale.language.languageCode?.identifier ?? "")
    }
}

// MARK: - Layout

enum Layout {
    /// Side margin of every screen.
    static let margin: CGFloat = 20
    static let cardRadius: CGFloat = 18
    static let tileRadius: CGFloat = 10
    /// Small marks: a tick box, a stamp's border, a placeholder bar.
    static let markRadius: CGFloat = 6
    /// Smallest tap target.
    static let tapTarget: CGFloat = 44
}

// MARK: - Motion

enum Motion {
    /// Things that move because the user moved them.
    static let touch = Animation.spring(duration: 0.28, bounce: 0.12)
    /// Things that arrive on screen.
    static let arrive = Animation.spring(duration: 0.5, bounce: 0.18)
    /// A slip leaving or tearing.
    static let leave = Animation.spring(duration: 0.42, bounce: 0)
    /// Something appearing in place without moving: a logo that has loaded, a screen replacing another.
    static let fade = Animation.easeOut(duration: 0.2)

    /// The animation to use, or nil when Reduce Motion is on and the change should be instant
    /// or cross-faded by the caller.
    @MainActor
    static func unlessReduced(_ animation: Animation) -> Animation? {
        UIAccessibility.isReduceMotionEnabled ? fade : animation
    }
}

extension View {
    /// The language and direction the app's screens get from the root, for a view that is drawn
    /// outside them: a picture made to be shared. Without it the year slip and the Savings Receipt
    /// were laid out left to right for an Arabic reader, with the device's formats.
    @MainActor
    func inTheAppsLanguage() -> some View {
        let rightToLeft = L10n.isRightToLeft ?? (UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft)
        return environment(\.locale, L10n.locale)
            .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
    }
}

extension AnyTransition {
    /// Fades in, and moves a little on the way unless Reduce Motion is on. Every transition that
    /// slides, scales or shifts goes through this: six of them moved whatever the setting said.
    @MainActor
    static func arriving(_ movement: AnyTransition) -> AnyTransition {
        UIAccessibility.isReduceMotionEnabled ? .opacity : .opacity.combined(with: movement)
    }
}

// MARK: - Haptics (nothing else in the app vibrates)

@MainActor
enum Feel {
    /// A choice changed.
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    /// One line printed on paper.
    static func tick() { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
    /// Keep: one firm tap.
    static func keep() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
    /// The tear starts along the perforation.
    static func tearStart() { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7) }
    /// The tear completes.
    static func tearEnd() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    /// A line landed on the Savings Receipt.
    static func landed() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

// MARK: - Paper

/// The outline of a slip: straight sides, with a torn (zigzag) edge where asked.
struct SlipShape: Shape {
    var tornTop = false
    var tornBottom = true
    var tooth: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let count = max(Int((rect.width / (tooth * 2)).rounded()), 1)
        let step = rect.width / CGFloat(count)

        path.move(to: CGPoint(x: rect.minX, y: rect.minY + (tornTop ? tooth : 0)))
        if tornTop {
            for i in 0..<count {
                let x = rect.minX + CGFloat(i) * step
                path.addLine(to: CGPoint(x: x + step / 2, y: rect.minY))
                path.addLine(to: CGPoint(x: x + step, y: rect.minY + tooth))
            }
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - (tornBottom ? tooth : 0)))
        if tornBottom {
            for i in 0..<count {
                let x = rect.maxX - CGFloat(i) * step
                path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY))
                path.addLine(to: CGPoint(x: x - step, y: rect.maxY - tooth))
            }
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }
}

/// A piece of paper on the ink background. Text inside defaults to `paperInk`.
///
/// The slip is drawn in the page's own appearance: its colours are the `paper…` ones, which are
/// off-white paper with dark print on the dark look and black card with light print on the light one.
/// It used to set a light colour scheme on whatever was inside; with colours that follow the
/// appearance, that turned the dark look's paper into the light look's black card.
struct PaperSlip<Content: View>: View {
    var tornTop = false
    var tornBottom = true
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(Color.paperInk)
            .tint(Color.paperInk)
            .padding(.horizontal, 20)
            .padding(.top, tornTop ? 26 : 20)
            .padding(.bottom, tornBottom ? 28 : 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paper, in: SlipShape(tornTop: tornTop, tornBottom: tornBottom))
    }
}

extension View {
    /// A picture made to be shared (a slip, the Savings Receipt, the year) looks as the app has always
    /// drawn it, whatever the appearance: ink around off-white paper. `ImageRenderer` draws in a light
    /// colour scheme unless told otherwise, which would have printed the light look's black card on ivory.
    func inTheSharedLook() -> some View {
        environment(\.colorScheme, .dark)
    }
}

/// The dashed line a slip tears along, or the rule between sections of a receipt.
struct Perforation: View {
    var body: some View {
        Line()
            .stroke(Color.paperInk.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

/// One printed line: a label on the leading side, an amount on the trailing side. Stacks
/// vertically at accessibility text sizes, and reads as one sentence to VoiceOver.
struct ProofLine: View {
    let label: String
    let value: String
    var emphasised = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // From the leading edge, whatever frame the line is given: inside a row a
                // fingertip tall and as wide as the slip, each pair sat centred on its own.
                VStack(alignment: .leading, spacing: 2) { labelText; valueUnderItsLabel }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // On one line; or the label wraps beside its value (an amount stays in its
                // column); or, when the value is long, it goes under the label.
                LineOrStack(spacing: 20, lineSpacing: 2, spread: true, alignment: .firstTextBaseline, besideShare: 0.6) {
                    labelText
                    valueText
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var labelText: some View {
        Text(label).font(.proof(.subheadline, weight: emphasised ? .semibold : .regular))
            // A receipt line wraps; it is never cut short ("On your sl…") when space is tight.
            .fixedSize(horizontal: false, vertical: true)
    }

    private var valueText: some View {
        Text(value)
            .font(.proof(.subheadline, weight: emphasised ? .bold : .medium))
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    /// On its own line, a figure is never broken in the middle ("114,881,88" above "0", a year
    /// of rupiah at the largest text size): it is drawn smaller until its longest part fits.
    private var valueUnderItsLabel: some View {
        let parts = Self.partsThatMayPart(value)
        return Text(parts)
            .wholeWords(parts, font: .proof(.subheadline, weight: emphasised ? .bold : .medium),
                        measuredIn: .subheadline, weight: emphasised ? .bold : .medium, monospaced: Font.proofIsMonospaced)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A value as it is written under its label: a currency and its figure may sit on two lines
    /// there ("IDR" above "114,881,880"). Money is written with a space that cannot break, and
    /// held to one line the whole amount was drawn at half the size of its own label.
    nonisolated static func partsThatMayPart(_ value: String) -> String {
        value.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }
}

/// A screen's title: serif, on one line. It shrinks before it wraps, and never hyphenates.
struct ScreenTitle: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.question(.largeTitle, weight: .bold))
            .foregroundStyle(Color.inkText)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// The screen's ink, with the status bar's strip kept solid: on a screen without a navigation bar,
    /// scrolled text otherwise slides under the clock and is drawn through it.
    func inkScreen() -> some View {
        // Full width first: a scroll view narrower than the screen must not leave black beside it.
        frame(maxWidth: .infinity)
            .background(Color.ink.ignoresSafeArea())
            .overlay(alignment: .top) {
                // Decoration: a line with no height at the top of the safe area, whose ink reaches up under the clock.
                // A colour is no element, so VoiceOver and the accessibility audit never meet it. It was a
                // GeometryReader marked `accessibilityHidden`, and that mark made an element of its own, which the
                // audit reported as having no description (0,0 402x62, 2026-11-28; gone without the mark, 2026-11-29).
                Color.ink
                    .ignoresSafeArea(edges: .top)
                    .frame(height: 0)
                    .allowsHitTesting(false)
            }
    }

    /// The place to tap is a fingertip in both directions, however short the word on it: "Done" in
    /// Arabic ("تم") is 15 points wide. The words stay at the edge they were on.
    func tapArea(_ alignment: Alignment = .center) -> some View {
        frame(minWidth: Layout.tapTarget, minHeight: Layout.tapTarget, alignment: alignment)
            .contentShape(Rectangle())
    }
}

/// A hairline between rows, in place of a card per row.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color.line).frame(height: 1).accessibilityHidden(true)
    }
}

/// A small coloured mark with a symbol, so state is never shown by colour alone.
struct StateMark: View {
    let state: MoneyState
    /// What the mark shows when the state's own symbol would say something untrue: a price rise is amber, to
    /// decide on, but it is a fact, and a question mark on it read as a doubt (the rating of 2026-11-23).
    var symbol: String? = nil
    /// The disc grows with the reader's text size, like the symbol inside it.
    @ScaledMetric(relativeTo: .caption2) private var side: CGFloat = 18

    var body: some View {
        Image(systemName: symbol ?? state.symbol)
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.ink)
            .frame(width: side, height: side)
            .background(state.color, in: Circle())
            .accessibilityHidden(true)
    }
}

/// The pause mark: two bars. One drawing at every size (it was drawn five times, in three
/// different proportions).
struct PauseMark: View {
    var height: CGFloat

    var body: some View {
        HStack(spacing: height * 0.23) {
            Capsule().frame(width: height * 0.27, height: height)
            Capsule().frame(width: height * 0.27, height: height)
        }
        .accessibilityHidden(true)
    }
}

/// The pause mark and the name, small: at the head of the first screen and of each slip that leaves
/// the app as a picture. The mark grows with the text beside it.
struct Wordmark: View {
    var text = "Pausely"
    @ScaledMetric(relativeTo: .headline) private var markHeight: CGFloat = 15

    var body: some View {
        // The mark's foot sits a tenth of its height under the baseline, where centring puts it
        // beside one line of text.
        let drop = markHeight * 0.1
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            // Beside the first line, where it sits when there is only one. Centred, with
            // "Pausely 2026" on two lines, it was between them.
            PauseMark(height: markHeight)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - drop }
            // A single word has nowhere to break: beside "Sign in" at the largest text size it
            // was "Pausel" above "y". With a year after it, it breaks at the space.
            Text(verbatim: text).font(.headline)
                .fixedSize(horizontal: !text.contains(" "), vertical: true)
        }
    }
}

// MARK: - Buttons

/// The app's buttons. `.main` is paper on ink (the one thing to do on a screen), `.keep` is mint
/// and used only for keeping money, `.quiet` is an outline, `.onPaper` is ink on a slip.
struct InkButtonStyle: ButtonStyle {
    enum Kind { case main, keep, quiet, onPaper, destructive }

    var kind: Kind = .main
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            // A button grows to hold its words. Squeezed for height (the welcome screen under a
            // banner at the largest text size), it cut them: "I already have an acc…".
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isEnabled ? foreground : Color.inkTextMuted)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isEnabled ? fill : (kind == .quiet ? Color.clear : Color.inkLifted),
                        in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
            .overlay {
                if kind == .quiet {
                    RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                        .stroke(Color.outline, lineWidth: 1)
                }
            }
            // Not available yet reads as quiet, never as faint: its text keeps a contrast of 7 to 1.
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(Motion.unlessReduced(Motion.touch), value: configuration.isPressed)
            .contentShape(Rectangle())
    }

    private var foreground: Color {
        switch kind {
        case .main: .ink
        case .keep: .ink
        case .quiet: .inkText
        case .onPaper: .paper
        case .destructive: .ink
        }
    }

    private var fill: Color {
        switch kind {
        case .main: .gold
        case .keep: .kept
        case .quiet: .oliveShadow.opacity(0.45)
        case .onPaper: .paperInk
        case .destructive: .due
        }
    }
}

/// The spinner a main button shows while its work runs. On the button's own fill it is the button's words'
/// colour; a button is usually off while it works, and on an off button's fill the light look draws it in
/// `spinnerOnOffButton` (`paperInk` there was 1.1 to 1). The dark look keeps `paperInk` either way.
struct ButtonSpinner: View {
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ProgressView().tint(isEnabled ? Color.paperInk : Color.spinnerOnOffButton)
    }
}

extension ButtonStyle where Self == InkButtonStyle {
    static var ink: InkButtonStyle { InkButtonStyle() }
    static func ink(_ kind: InkButtonStyle.Kind) -> InkButtonStyle { InkButtonStyle(kind: kind) }
}
