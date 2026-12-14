import LocalAuthentication
import SwiftUI
import UIKit

/// What the iPhone can confirm its owner with, and the asking itself. A stand-in in tests and demos.
@MainActor
protocol DeviceOwnerCheck {
    /// Face ID, Touch ID or Optic ID when one is set up, else the passcode; nil when the iPhone has no passcode.
    var kind: AppLock.Kind? { get }
    /// True once the owner has been confirmed; false when they cancelled or could not be.
    func confirm(reason: String) async -> Bool
}

/// The real check: LocalAuthentication's device-owner policy (biometrics, with the passcode to fall back on).
struct SystemDeviceOwnerCheck: DeviceOwnerCheck {
    var kind: AppLock.Kind? {
        let owner = LAContext()
        var error: NSError?
        guard owner.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return nil }
        let biometric = LAContext()
        guard biometric.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return .passcode }
        switch biometric.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .passcode
        }
    }

    func confirm(reason: String) async -> Bool {
        let context = LAContext()
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

/// The optional lock on opening Pausely (Profile → Privacy & security), off unless the person turns it on.
/// When on, Pausely asks for Face ID, Touch ID, Optic ID or the iPhone's passcode when it opens, and when it
/// comes back after more than `grace` in the background: a look at a message, Apple's purchase sheet or the
/// Settings page a cancellation sends someone to does not ask again. The lock is a window above every other
/// (sheets included), put up as the scene comes forward, before the app's first frame is seen. The app
/// switcher's cover (`PrivacyCover`) is separate and always on. Widgets, reminders, Spotlight and Shortcuts
/// are outside the lock, and the setting's own words say so.
@MainActor
final class AppLock: ObservableObject {
    enum Kind: Equatable {
        case faceID, touchID, opticID, passcode
    }

    static let shared = AppLock(check: launchCheck(), defaults: launchDefaults())
    static let enabledKey = "app_lock_enabled"
    static let grace: TimeInterval = 30

    @Published private(set) var isLocked = false
    private let check: DeviceOwnerCheck
    private let defaults: UserDefaults
    /// On the continuous clock, which keeps counting while the iPhone sleeps and does not move when the
    /// date and time are changed in Settings: setting the clock back must not stretch the 30 seconds.
    private var backgroundedAt: ContinuousClock.Instant?
    private var hasOpened = false
    private var asking = false
    /// The iPhone's own prompt comes up by itself once per lock; after a cancel, the button asks.
    private(set) var offeredByItself = false
    private var observers: [NSObjectProtocol] = []
    private var window: UIWindow?

    init(check: DeviceOwnerCheck, defaults: UserDefaults) {
        self.check = check
        self.defaults = defaults
    }

    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }
    var kind: Kind? { check.kind }

    /// Whether the app, opening or coming back now, asks first. Pure, for the tests. A time away that comes
    /// out negative cannot be trusted, so it asks.
    static func locks(enabled: Bool, available: Bool, firstOpening: Bool,
                      backgroundedAt: ContinuousClock.Instant?, now: ContinuousClock.Instant) -> Bool {
        guard enabled, available else { return false }
        if firstOpening { return true }
        guard let backgroundedAt else { return false }
        let away = backgroundedAt.duration(to: now)
        return away > .seconds(grace) || away < .zero
    }

    // MARK: Opening and leaving

    /// Called once at launch, before any scene connects.
    func install() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIScene.willEnterForegroundNotification, object: nil, queue: .main) { note in
            let scene = note.object as? UIWindowScene
            MainActor.assumeIsolated { AppLock.shared.comingForward(scene) }
        })
        observers.append(center.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.wentAway() }
        })
    }

    func comingForward(_ scene: UIWindowScene?, now: ContinuousClock.Instant = .now) {
        let first = !hasOpened
        hasOpened = true
        if Self.locks(enabled: isEnabled, available: kind != nil, firstOpening: first, backgroundedAt: backgroundedAt, now: now) {
            lock()
        }
        backgroundedAt = nil
        if isLocked, let scene { showWindow(on: scene) }
    }

    func wentAway(now: ContinuousClock.Instant = .now) {
        if backgroundedAt == nil { backgroundedAt = now }
    }

    private func lock() {
        guard !isLocked else { return }
        isLocked = true
        offeredByItself = false
    }

    // MARK: Unlocking

    /// Asks the iPhone. While it is asking, a second call does nothing. With no passcode left on the iPhone
    /// there is nothing to ask with, and the lock opens: the iPhone itself no longer locks.
    func unlock() async {
        guard isLocked, !asking else { return }
        guard kind != nil else { return letIn() }
        asking = true
        defer { asking = false }
        if await check.confirm(reason: L10n.string("Unlock Pausely")) { letIn() }
    }

    /// The lock screen asks once by itself when it comes up with the app active.
    func offerOnce() async {
        guard isLocked, !offeredByItself else { return }
        offeredByItself = true
        #if DEBUG
        // The demo's stand-in has no prompt to show: the lock screen stays until its button is tapped.
        if check is StandInOwnerCheck { return }
        #endif
        await unlock()
    }

    private func letIn() {
        isLocked = false
        hideWindow()
    }

    // MARK: The setting

    /// Turning it on asks first, so nobody turns on a lock they cannot open. Answers whether it is now as asked.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        guard on != isEnabled else { return true }
        if on {
            guard kind != nil, await check.confirm(reason: L10n.string("Confirm it's you to lock Pausely")) else { return false }
        }
        objectWillChange.send()
        defaults.set(on, forKey: Self.enabledKey)
        return true
    }

    // MARK: The window

    private func showWindow(on scene: UIWindowScene) {
        guard window == nil else { return }
        let host = UIHostingController(rootView: AppLockScreen(lock: self).environment(\.locale, L10n.locale))
        let lockWindow = UIWindow(windowScene: scene)
        lockWindow.windowLevel = .alert + 1
        lockWindow.rootViewController = host
        lockWindow.makeKeyAndVisible()
        window = lockWindow
        // Covered is not enough for VoiceOver, which can still reach a window underneath: the app's own
        // windows leave the accessibility tree until the lock opens.
        for other in scene.windows where other !== lockWindow { other.accessibilityElementsHidden = true }
    }

    private func hideWindow() {
        guard let lockWindow = window else { return }
        let scene = lockWindow.windowScene
        lockWindow.isHidden = true
        window = nil
        for other in scene?.windows ?? [] { other.accessibilityElementsHidden = false }
        scene?.windows.first { $0.windowLevel == .normal && !$0.isHidden }?.makeKey()
    }

    // MARK: Launch

    private static func launchCheck() -> DeviceOwnerCheck {
        #if DEBUG
        if LaunchFlag.isSet("--demo-app-lock") { return StandInOwnerCheck() }
        #endif
        return SystemDeviceOwnerCheck()
    }

    /// A demo keeps its switch out of the saved settings, so the next ordinary launch is not locked.
    private static func launchDefaults() -> UserDefaults {
        #if DEBUG
        if LaunchFlag.isSet("--demo-app-lock"), let demo = UserDefaults(suiteName: "demo-app-lock") {
            demo.set(true, forKey: enabledKey)
            return demo
        }
        #endif
        return .standard
    }
}

#if DEBUG
/// `--demo-app-lock`: an iPhone with Face ID that confirms its owner whenever asked. No prompt comes up by
/// itself (`offerOnce`), so the lock screen stays to be seen until its button is tapped.
struct StandInOwnerCheck: DeviceOwnerCheck {
    var kind: AppLock.Kind? { .faceID }
    func confirm(reason: String) async -> Bool { true }
}
#endif

extension AppLock.Kind {
    /// How the lock is opened, as the iPhone names it: "Face ID", or the passcode in the sentence's words.
    var name: String {
        switch self {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        case .passcode: L10n.string("your passcode")
        }
    }
}

/// What shows while Pausely is locked: the pause mark on ink, one line, and the way in.
struct AppLockScreen: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            PauseMark(height: 44)
                .foregroundStyle(Color.paper)
                .accessibilityHidden(true)
            Text(verbatim: L10n.string("Pausely is locked"))
                .font(.question(.title2))
                .foregroundStyle(Color.inkText)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                Task { await lock.unlock() }
            } label: {
                Text(verbatim: L10n.string("Unlock with \(lock.kind?.name ?? L10n.string("your passcode"))"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.ink)
            .accessibilityIdentifier("appLockUnlock")
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
        .readableWidth()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ink.ignoresSafeArea())
        .task {
            if UIApplication.shared.applicationState == .active { await lock.offerOnce() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await lock.offerOnce() }
        }
    }
}
