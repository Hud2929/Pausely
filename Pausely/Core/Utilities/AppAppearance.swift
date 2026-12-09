import SwiftUI
import UIKit

/// Light or dark, as chosen in Profile → Appearance, or as the iPhone is set (the default). Saved in
/// `UserDefaults.standard` under `app_appearance`; the widgets are told when it changes.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "app_appearance"

    var id: String { rawValue }

    /// The saved choice. Nothing saved, or anything it doesn't know, is the iPhone's own setting.
    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .system
    }

    /// What the scene is told. Nothing, for the iPhone's own setting.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// The choice's name in the app's language. "Same as iPhone" reads "Same as iPad" on an iPad.
    var title: String {
        switch self {
        case .system: L10n.string("Same as iPhone")
        case .light: L10n.string("Light")
        case .dark: L10n.string("Dark")
        }
    }

    /// The look in effect for what is saved. A DEBUG launch for captures, tours and UI tests takes its
    /// look from `--demo-appearance` (dark when it isn't given, as every capture has been), so the
    /// simulator's own setting never decides a picture, until a choice is made in the app.
    @MainActor
    static func inEffect(stored: String) -> AppAppearance {
        #if DEBUG
        if !chosenThisLaunch, let forced = DebugLaunchRouter.demoAppearance { return forced }
        #endif
        return AppAppearance(stored: stored)
    }

    #if DEBUG
    /// Set when the person picks a look in this launch: from then on the choice wins over the launch's.
    @MainActor static var chosenThisLaunch = false
    #endif
}

/// The chosen look on every window scene's traits, as `SceneDirection` does for the direction. SwiftUI
/// takes its colour scheme from there, and so does everything UIKit draws for the app: sheets, alerts,
/// the keyboard, the share sheet, the system's bars and switches, and the privacy cover.
@MainActor
enum SceneAppearance {
    private static var observers: [NSObjectProtocol] = []

    /// The look in effect for what is saved now.
    static var saved: AppAppearance {
        AppAppearance.inEffect(stored: UserDefaults.standard.string(forKey: AppAppearance.key) ?? AppAppearance.system.rawValue)
    }

    static func apply(_ appearance: AppAppearance) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            apply(appearance, to: scene)
        }
    }

    static func apply(_ appearance: AppAppearance, to scene: UIWindowScene) {
        if appearance == .system {
            if scene.traitOverrides.contains(UITraitUserInterfaceStyle.self) {
                scene.traitOverrides.remove(UITraitUserInterfaceStyle.self)
            }
        } else {
            scene.traitOverrides.userInterfaceStyle = appearance.interfaceStyle
        }
    }

    /// Called once at launch: each scene gets the look as it connects, before its first frame is drawn.
    /// Put on when the root appeared, a phone in light with the app set to dark could draw one light frame.
    static func applyAsScenesConnect() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil,
                                                                queue: .main) { notification in
            let scene = notification.object as? UIWindowScene
            MainActor.assumeIsolated {
                if let scene { apply(saved, to: scene) }
            }
        })
    }
}

/// Puts the saved look on the scene when the app's root appears and whenever it changes.
struct ChosenAppearance: ViewModifier {
    @AppStorage(AppAppearance.key) private var stored = AppAppearance.system.rawValue

    func body(content: Content) -> some View {
        content
            .onAppear { SceneAppearance.apply(AppAppearance.inEffect(stored: stored)) }
            .onChange(of: stored) { _, now in SceneAppearance.apply(AppAppearance.inEffect(stored: now)) }
    }
}
