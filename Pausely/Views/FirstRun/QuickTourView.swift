import SwiftUI

/// Drives the live in-app walkthrough over `MainTabView`: remembers which tab to return to,
/// holds the current step, and tracks the on-screen frame of the control each step spotlights.
@MainActor
final class QuickTourController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var page = 0
    @Published private(set) var activeSpotlightGlobalRect: CGRect?

    private(set) var returnTab = 0
    private var reportedRects: [QuickTour.Target: CGRect] = [:]

    let pages = QuickTour.pages

    var currentPage: QuickTour.Page { pages[page] }
    var activeTarget: QuickTour.Target? { isActive ? pages[page].target : nil }
    var activeTab: Int? { isActive ? pages[page].tab : nil }

    func start(returningTo tab: Int) {
        returnTab = tab
        page = 0
        isActive = true
        activeSpotlightGlobalRect = reportedRects[pages[0].target]
    }

    func move(by step: Int) {
        let next = page + step
        guard pages.indices.contains(next) else { return }
        page = next
        activeSpotlightGlobalRect = reportedRects[pages[next].target]
    }

    @discardableResult
    func finish() -> Int {
        isActive = false
        activeSpotlightGlobalRect = nil
        return returnTab
    }

    /// Records the global frame of a spotlight target. Publishes only while the walkthrough is open
    /// on that exact target, so normal scrolling causes zero extra redraws.
    func report(target: QuickTour.Target, globalRect: CGRect) {
        reportedRects[target] = globalRect
        guard isActive, pages[page].target == target else { return }
        if let existing = activeSpotlightGlobalRect, Self.rectsClose(existing, globalRect) {
            return
        }
        activeSpotlightGlobalRect = globalRect
    }

    func clear(target: QuickTour.Target) {
        reportedRects.removeValue(forKey: target)
        if isActive, pages[page].target == target {
            activeSpotlightGlobalRect = nil
        }
    }

    private static func rectsClose(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 2 && abs(lhs.minY - rhs.minY) < 2
            && abs(lhs.width - rhs.width) < 2 && abs(lhs.height - rhs.height) < 2
    }
}

extension EnvironmentValues {
    @Entry var quickTourController: QuickTourController?
    @Entry var quickTourActiveTarget: QuickTour.Target?
}

extension View {
    /// Marks a real control as a spotlight target for the live walkthrough.
    func quickTourTarget(_ target: QuickTour.Target, active: Bool = true) -> some View {
        modifier(QuickTourTargetModifier(target: target, active: active))
    }

    /// Scrolls a `ScrollView` or `List` to the walkthrough's target whenever that step activates on this tab.
    func quickTourScroll<ID: Hashable>(for targets: Set<QuickTour.Target>,
                                       idForTarget: @escaping (QuickTour.Target) -> ID?) -> some View {
        modifier(QuickTourScrollModifier(targets: targets, idForTarget: idForTarget))
    }
}

private struct QuickTourTargetModifier: ViewModifier {
    let target: QuickTour.Target
    let active: Bool
    @Environment(\.quickTourController) private var controller

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { rect in
                guard active else { return }
                controller?.report(target: target, globalRect: rect)
            }
            .onChange(of: active) { _, isNowActive in
                if !isNowActive { controller?.clear(target: target) }
            }
            .onDisappear {
                if active { controller?.clear(target: target) }
            }
    }
}

private struct QuickTourScrollModifier<ID: Hashable>: ViewModifier {
    let targets: Set<QuickTour.Target>
    let idForTarget: (QuickTour.Target) -> ID?
    @Environment(\.quickTourActiveTarget) private var activeTarget

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: activeTarget, initial: true) { _, target in
                guard let target, targets.contains(target), let id = idForTarget(target) else { return }
                proxy.scrollTo(id, anchor: .top)
            }
        }
    }
}

/// The live in-app walkthrough overlay (`QuickTour`): dims everything outside the active control,
/// draws a crisp gold spotlight frame around it, and anchors an Ink-and-Paper coach-mark card with a
/// pointer aimed straight at what the step explains.
struct QuickTourView: View {
    @ObservedObject var controller: QuickTourController
    let onFinish: (Int) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var containerGlobal: CGRect = .zero
    @State private var measuredCardHeight: CGFloat = 0

    private var pages: [QuickTour.Page] { controller.pages }
    private var page: Int { controller.page }
    private var current: QuickTour.Page { controller.currentPage }
    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        GeometryReader { proxy in
            let containerSize = proxy.size
            let safe = proxy.safeAreaInsets
            let safeBounds = CGRect(
                x: safe.leading,
                y: safe.top,
                width: max(0, containerSize.width - safe.leading - safe.trailing),
                height: max(0, containerSize.height - safe.top - safe.bottom)
            )
            let spotlight = resolvedSpotlight(in: safeBounds)
            let cardWidth = min(max(0, containerSize.width - Layout.margin * 2), ReadableWidth.maxWidth)
            let cardMinX = (containerSize.width - cardWidth) / 2
            let effectiveHeight = measuredCardHeight > 0 ? measuredCardHeight : 240
            let placement = QuickTour.placement(
                for: spotlight,
                in: safeBounds,
                cardHeight: effectiveHeight,
                largeText: typeSize.isAccessibilitySize
            )
            let caretEdge: CalloutBubbleShape.CaretEdge? = {
                switch placement {
                case .below: return .top
                case .above: return .bottom
                case .centered: return nil
                }
            }()
            let cardTop: CGFloat = {
                switch placement {
                case .below:
                    let spot = spotlight ?? .zero
                    let ideal = spot.maxY + 8
                    let maxTop = max(safeBounds.minY + 12, safeBounds.maxY - effectiveHeight - 12)
                    return min(ideal, maxTop)
                case .above:
                    let spot = spotlight ?? .zero
                    let ideal = spot.minY - 8 - effectiveHeight
                    return max(ideal, safeBounds.minY + 12)
                case .centered:
                    return safeBounds.minY + max(12, (safeBounds.height - effectiveHeight) / 2)
                }
            }()
            let cardRect = CGRect(x: cardMinX, y: cardTop, width: cardWidth, height: effectiveHeight)
            let caretX = spotlight.map { QuickTour.caretOffsetX(targetCenterX: $0.midX, cardRect: cardRect) } ?? cardWidth / 2

            ZStack(alignment: .topLeading) {
                // Single persistent dimmed ink veil with a live cutout over the active control.
                Color.ink.opacity(0.76)
                    .mask(alignment: .topLeading) {
                        SpotlightCutout(cutout: spotlight ?? .zero, cornerRadius: Layout.cardRadius)
                            .fill(style: FillStyle(eoFill: true))
                    }
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)

                if let spotlight {
                    SpotlightBorder(cutout: spotlight, cornerRadius: Layout.cardRadius)
                        .fill(Color.clear)
                        .overlay {
                            SpotlightBorder(cutout: spotlight, cornerRadius: Layout.cardRadius)
                                .stroke(Color.gold, lineWidth: 2)
                        }
                        .contentShape(SpotlightBorder(cutout: spotlight, cornerRadius: Layout.cardRadius))
                        .onTapGesture {
                            if isLast { finish() } else { move(by: 1) }
                        }
                        .accessibilityHidden(true)
                }

                if placement == .centered && typeSize.isAccessibilitySize {
                    ScrollView {
                        calloutCard(caretEdge: nil, caretX: cardWidth / 2)
                            .frame(width: cardWidth)
                            .padding(.vertical, 24)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, safe.top)
                    .padding(.bottom, safe.bottom)
                } else {
                    calloutCard(caretEdge: caretEdge, caretX: caretX)
                        .frame(width: cardWidth)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            if abs(height - measuredCardHeight) > 1 {
                                measuredCardHeight = height
                            }
                        }
                        .offset(x: cardMinX, y: cardTop)
                }
            }
            .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                if abs(frame.minX - containerGlobal.minX) > 1 || abs(frame.minY - containerGlobal.minY) > 1
                    || abs(frame.width - containerGlobal.width) > 1 || abs(frame.height - containerGlobal.height) > 1 {
                    containerGlobal = frame
                }
            }
            .animation(Motion.unlessReduced(Motion.touch), value: spotlight)
        }
        .ignoresSafeArea()
        .gesture(swipe)
        .onAppear {
            if UIAccessibility.isVoiceOverRunning { titleFocused = true }
        }
    }

    private func resolvedSpotlight(in safeBounds: CGRect) -> CGRect? {
        guard !typeSize.isAccessibilitySize,
              containerGlobal.width > 0,
              let global = controller.activeSpotlightGlobalRect else { return nil }
        let local = CGRect(
            x: global.minX - containerGlobal.minX,
            y: global.minY - containerGlobal.minY,
            width: global.width,
            height: global.height
        )
        let padded = QuickTour.paddedSpotlight(local, inset: 10, clampedTo: safeBounds)
        return padded.isEmpty ? nil : padded
    }

    private func calloutCard(caretEdge: CalloutBubbleShape.CaretEdge?, caretX: CGFloat) -> some View {
        let shape = CalloutBubbleShape(cornerRadius: Layout.cardRadius, caretEdge: caretEdge, caretX: caretX)
        return VStack(alignment: .leading, spacing: 0) {
            topRow
            progressBar.padding(.top, 10)
            stepContent
                .padding(.top, 14)
            actionRow.padding(.top, 16)
        }
        .padding(.horizontal, Layout.margin)
        .padding(.top, caretEdge == .top ? 26 : 16)
        .padding(.bottom, caretEdge == .bottom ? 26 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.inkRaised, in: shape)
        .overlay {
            shape.stroke(Color.gold, lineWidth: 1.5)
        }
        .accessibilityAddTraits(.isModal)
    }

    private var topRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: current.symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.gold)
                    .accessibilityHidden(true)
                Text(verbatim: L10n.string("Step \(page + 1): \(current.tabTitle)"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.gold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quickTourStep")
            }
            Spacer(minLength: 8)
            if !isLast {
                Button { finish() } label: {
                    Text("Skip")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkTextMuted)
                        .tapArea(.trailing)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quickTourSkip")
            }
        }
    }

    private var progressBar: some View {
        HStack(spacing: 6) {
            ForEach(pages) { item in
                RoundedRectangle(cornerRadius: Layout.markRadius, style: .continuous)
                    .fill(item.id <= page ? Color.gold : Color.oliveShadow)
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }

    private var stepContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: current.title)
                .font(.question(.title2))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("quickTourTitle")

            Text(verbatim: current.body)
                .font(.body)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("quickTourBody")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var actionRow: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                primaryButton
                if page > 0 {
                    Button { move(by: -1) } label: { Text("Back") }
                        .buttonStyle(.ink(.quiet))
                        .accessibilityIdentifier("quickTourBack")
                }
            }
        } else {
            HStack(spacing: 12) {
                if page > 0 {
                    Button { move(by: -1) } label: {
                        Image(systemName: "chevron.backward")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(Color.inkText)
                            .frame(width: 54, height: 54)
                            .background(Color.oliveShadow.opacity(0.45),
                                        in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                                    .stroke(Color.outline, lineWidth: 1)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Back"))
                    .accessibilityIdentifier("quickTourBack")
                }
                primaryButton
            }
        }
    }

    private var primaryButton: some View {
        Button {
            if isLast { finish() } else { move(by: 1) }
        } label: {
            if isLast { Text("Get started") } else { Text("Continue") }
        }
        .buttonStyle(.ink)
        .accessibilityIdentifier(isLast ? "quickTourDone" : "quickTourNext")
    }

    /// A swipe toward the start of the line moves on and one toward its end goes back, as pages turn in
    /// the language the app is in (in Arabic the next step comes in from the left).
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let width = value.translation.width
                guard abs(width) > abs(value.translation.height), abs(width) > 50 else { return }
                let forward = layoutDirection == .rightToLeft ? width > 0 : width < 0
                move(by: forward ? 1 : -1)
            }
    }

    private func move(by step: Int) {
        let next = page + step
        guard pages.indices.contains(next) else { return }
        Feel.selection()
        controller.move(by: step)
        if UIAccessibility.isVoiceOverRunning { titleFocused = true }
    }

    private func finish() {
        Feel.tick()
        let tab = controller.finish()
        onFinish(tab)
    }
}

/// Even-odd mask shape that punches a smooth rounded cutout around the spotlighted control.
private struct SpotlightCutout: Shape {
    var cutout: CGRect
    var cornerRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(cutout.origin.x, cutout.origin.y),
                AnimatablePair(cutout.size.width, cutout.size.height)
            )
        }
        set {
            cutout = CGRect(
                x: newValue.first.first,
                y: newValue.first.second,
                width: newValue.second.first,
                height: newValue.second.second
            )
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        if !cutout.isEmpty {
            let radius = min(cornerRadius, cutout.width / 2, cutout.height / 2)
            path.addRoundedRect(in: cutout, cornerSize: CGSize(width: radius, height: radius))
        }
        return path
    }
}

/// Gold border drawn in the exact same physical coordinate space as `SpotlightCutout`, so the
/// frame aligns to the cutout pixel-for-pixel in both left-to-right and Arabic right-to-left layouts.
private struct SpotlightBorder: Shape {
    var cutout: CGRect
    var cornerRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(cutout.origin.x, cutout.origin.y),
                AnimatablePair(cutout.size.width, cutout.size.height)
            )
        }
        set {
            cutout = CGRect(
                x: newValue.first.first,
                y: newValue.first.second,
                width: newValue.second.first,
                height: newValue.second.second
            )
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !cutout.isEmpty else { return path }
        let radius = min(cornerRadius, cutout.width / 2, cutout.height / 2)
        path.addRoundedRect(in: cutout, cornerSize: CGSize(width: radius, height: radius))
        return path
    }
}

/// One continuous rounded card with an optional triangular pointer caret on its top or bottom edge,
/// so the gold border flows around both the card and its arrow without a seam.
private struct CalloutBubbleShape: Shape {
    enum CaretEdge { case top, bottom }

    var cornerRadius: CGFloat
    var caretEdge: CaretEdge?
    var caretX: CGFloat
    var caretWidth: CGFloat = 18
    var caretHeight: CGFloat = 10

    var animatableData: CGFloat {
        get { caretX }
        set { caretX = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard let edge = caretEdge else {
            return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
        }
        let topY = edge == .top ? rect.minY + caretHeight : rect.minY
        let bottomY = edge == .bottom ? rect.maxY - caretHeight : rect.maxY
        let bodyHeight = max(0, bottomY - topY)
        let r = min(cornerRadius, rect.width / 2, bodyHeight / 2)
        let halfW = caretWidth / 2
        let minCX = rect.minX + r + halfW
        let maxCX = max(minCX, rect.maxX - r - halfW)
        let cx = min(max(caretX, minCX), maxCX)

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: topY))
        if edge == .top {
            p.addLine(to: CGPoint(x: cx - halfW, y: topY))
            p.addLine(to: CGPoint(x: cx, y: rect.minY))
            p.addLine(to: CGPoint(x: cx + halfW, y: topY))
        }
        p.addLine(to: CGPoint(x: rect.maxX - r, y: topY))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: topY + r), radius: r,
                 startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: bottomY - r))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: bottomY - r), radius: r,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        if edge == .bottom {
            p.addLine(to: CGPoint(x: cx + halfW, y: bottomY))
            p.addLine(to: CGPoint(x: cx, y: rect.maxY))
            p.addLine(to: CGPoint(x: cx - halfW, y: bottomY))
        }
        p.addLine(to: CGPoint(x: rect.minX + r, y: bottomY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: bottomY - r), radius: r,
                 startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: topY + r))
        p.addArc(center: CGPoint(x: rect.minX + r, y: topY + r), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

#Preview {
    MainTabView(startsQuickTour: true)
}
