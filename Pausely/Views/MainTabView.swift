import SwiftUI

// MARK: - The four tabs
struct MainTabView: View {
    var startsQuickTour = false
    @State private var selectedTab = MainTabView.launchTab

    /// DEBUG only: `--demo-tab=N` opens tab N (0 Dashboard, 1 Subscriptions, 2 Insights, 3 Profile) for screenshots.
    private static var launchTab: Int {
        LaunchFlag.value(of: "--demo-tab").flatMap(Int.init) ?? 0
    }
    /// DEBUG only: `--demo-first-run-plan` opens the three setup questions over Home (`=lead` at the
    /// reminder-lead question), as they open after a first sign-up, for captures and UI tests.
    private static var demoPlanStep: Int? {
        LaunchFlag.value(of: "--demo-first-run-plan").map { $0 == "lead" ? 1 : 0 }
    }
    @State private var deepLinkedSubscription: Subscription?
    @State private var showingFirstRunPaywall = false
    @State private var hasOpenedDemoPlan = false
    @AppStorage("hasSeenFirstRunPaywall") private var hasSeenFirstRunPaywall = false
    @AppStorage("pendingFirstRunPlan") private var pendingFirstRunPlan = false
    @AppStorage("hasPromptedNotificationsAfterSignUp") private var hasPromptedNotificationsAfterSignUp = false
    /// Someone new on this iPhone (`QuickTour`): the walkthrough opens once, after the setup questions or without them.
    @AppStorage(QuickTour.pendingKey) private var quickTourPending = false
    @StateObject private var quickTour = QuickTourController()
    @State private var hasStartedDemoTour = false
    @ObservedObject private var authManager = AuthManager.shared
    @ObservedObject private var subscriptionStore = SubscriptionStore.shared
    @ObservedObject private var verdictCenter = VerdictCenter.shared
    @ObservedObject private var paymentManager = PaymentManager.shared

    var body: some View {
        // The system tab bar: it translates, scales with text size, and is Liquid Glass on iOS 26.
        TabView(selection: $selectedTab) {
            Tab(value: 0) {
                NavigationStack { DashboardView().navigationBarHidden(true) }
            } label: {
                Label("Home", systemImage: "house")
            }
            .accessibilityIdentifier("tabHome")

            Tab(value: 1) {
                NavigationStack {
                    SubscriptionsView(deepLinkedSubscription: $deepLinkedSubscription)
                        .navigationBarHidden(true)
                }
            } label: {
                Label("Subscriptions", systemImage: "list.bullet")
            }
            .accessibilityIdentifier("tabSubscriptions")

            Tab(value: 2) {
                NavigationStack { AnalysisView().navigationBarHidden(true) }
            } label: {
                Label("Insights", systemImage: "chart.bar")
            }
            .accessibilityIdentifier("tabAnalysis")

            Tab(value: 3) {
                NavigationStack { ProfileView().navigationBarHidden(true) }
            } label: {
                Label("Profile", systemImage: "person")
            }
            .accessibilityIdentifier("tabProfile")
        }
        .tint(Color.gold)
        .environment(\.quickTourController, quickTour)
        .environment(\.quickTourActiveTarget, quickTour.activeTarget)
        .notice($subscriptionStore.lastErrorMessage)
        .onChange(of: quickTour.activeTab) { _, tab in
            guard let tab, selectedTab != tab else { return }
            selectedTab = tab
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToProfileTab)) { _ in
            withAnimation(Motion.unlessReduced(Motion.touch)) { selectedTab = 3 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToAnalysisTab)) { _ in
            withAnimation(Motion.unlessReduced(Motion.touch)) { selectedTab = 2 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToSubscriptionsTab)) { _ in
            withAnimation(Motion.unlessReduced(Motion.touch)) { selectedTab = 1 }
        }
        // A tap on a widget, a Spotlight result or a link asked for one subscription. Keep it pending
        // until the list finishes loading/fetching instead of dropping cold-launch requests.
        .onChange(of: verdictCenter.subscriptionToShow, initial: true) { _, _ in
            resolvePendingSubscriptionToShow()
        }
        .onChange(of: subscriptionStore.subscriptions) { _, _ in
            resolvePendingSubscriptionToShow()
        }
        .task(id: authManager.currentUser?.id) {
            // Unit tests host the app process without driving its screens; never let the live tab
            // hydrate the shared store while a unit test holds a StoreSandbox.
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            // Someone else's history must never show up after a different account signs in.
            // Upgrading from guest mode adopts local data and queues it for cloud sync.
            await LocalUserData.claim(for: authManager.currentUser?.id)
            await NotificationManager.shared.refreshStatus()
            if PermissionMoment.asksOnFirstSignUp(status: NotificationManager.shared.status,
                                                  alreadyPrompted: hasPromptedNotificationsAfterSignUp),
               !LaunchFlag.uiTesting.isSet, !LaunchFlag.demoMode.isSet, !LaunchFlag.screenshots.isSet {
                hasPromptedNotificationsAfterSignUp = true
                await NotificationManager.shared.requestPermission()
            }
            subscriptionStore.showList()
            await subscriptionStore.fetchSubscriptions()
            await LifecycleSync.shared.sync()
            await PausePlanSync.shared.sync()
            resolvePendingSubscriptionToShow(dropIfMissing: true)
            // The slip made before the account existed joins the list once it has loaded.
            let hadPendingTally = PendingTally.load() != nil
            await TallyImporter.importPending(into: subscriptionStore)
            // Pro tracks everything: lines kept for later whose import was skipped when Pro came (the list was
            // loading then) join now, as nothing shows them under Pro.
            if paymentManager.isUnlocked(.unlimitedSubscriptions), !LaunchFlag.isDemoLaunch, !TallyImporter.waitingLines().isEmpty,
               !subscriptionStore.isLoading, subscriptionStore.lastFetchDate != nil || !AuthManager.shared.isSignedIntoCloud {
                await TallyImporter.importWaiting(into: subscriptionStore)
            }
            // If Pro was started during RevealStep while the store was hidden, add Pausely's own
            // trial line now so its Day-5 reminder is scheduled immediately on Home.
            await PaymentManager.shared.autoAddPauselyProIfNeeded()
            // Present the quick 3-question curation (plus Day 1–7 trial plan for Free users) once right
            // after onboarding finishes — including users who upgraded on RevealStep so they still set
            // their focus & reminder lead time.
            let shouldPresentPlan = hadPendingTally || pendingFirstRunPlan
            if shouldPresentPlan {
                pendingFirstRunPlan = false
            }
            if shouldPresentPlan, !hasSeenFirstRunPaywall,
               !LaunchFlag.uiTesting.isSet, !LaunchFlag.demoMode.isSet, !LaunchFlag.screenshots.isSet {
                if !paymentManager.isPremium {
                    await StoreKitManager.shared.loadProducts()
                }
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled {
                    hasSeenFirstRunPaywall = true
                    showingFirstRunPaywall = true
                }
            } else {
                await presentQuickTourIfPending()
            }
        }
        // A reminder tap (or "Review") opens the keep-or-cancel decision for that subscription.
        .sheet(item: $verdictCenter.presented, onDismiss: {
            ReviewPromptManager.shared.askAfterDecisionMade()
        }) { request in
            RenewalVerdictView(subscriptionId: request.subscriptionId)
        }
        .sheet(isPresented: $verdictCenter.showingPausePlan) {
            PausePlanView()
        }
        .sheet(isPresented: $verdictCenter.showingSavingsReceipt) {
            SavingsReceiptView()
        }
        .sheet(isPresented: $verdictCenter.showingCheckIn) {
            MonthlyCheckInView()
        }
        .sheet(isPresented: $showingFirstRunPaywall, onDismiss: {
            Task { await presentQuickTourIfPending() }
        }) {
            FirstRunPlanFlow(startStep: Self.demoPlanStep ?? 0)
        }
        .overlay {
            if quickTour.isActive {
                QuickTourView(controller: quickTour) { returnTab in
                    selectedTab = returnTab
                }
                .transition(.opacity)
            }
        }
        .task {
            if startsQuickTour, !hasStartedDemoTour {
                hasStartedDemoTour = true
                quickTour.start(returningTo: selectedTab)
            }
            // Once the launch mark has gone, as after a real sign-up: opened under it, the questions
            // took no taps in two UI test runs of four.
            guard Self.demoPlanStep != nil, !hasOpenedDemoPlan else { return }
            hasOpenedDemoPlan = true
            try? await Task.sleep(for: .seconds(1.5))
            showingFirstRunPaywall = true
        }
        .whatsNewSheet()
    }

    /// Opens the live walkthrough for someone new once Home is theirs: after a moment, and only with nothing else over it.
    /// It counts as shown when it opens, so closing the app halfway does not bring it back.
    private func presentQuickTourIfPending() async {
        let automated = LaunchFlag.uiTesting.isSet || LaunchFlag.isDemoLaunch
        guard quickTourPending, !automated else { return }
        try? await Task.sleep(for: .milliseconds(600))
        let busy = showingFirstRunPaywall || quickTour.isActive || verdictCenter.presented != nil
            || verdictCenter.showingPausePlan || verdictCenter.showingSavingsReceipt || verdictCenter.showingCheckIn
            || verdictCenter.subscriptionToShow != nil
        guard !Task.isCancelled,
              QuickTour.presents(pending: quickTourPending, automated: automated, anotherSheetIsUp: busy) else { return }
        QuickTour.markShown()
        quickTour.start(returningTo: 0)
    }

    private func resolvePendingSubscriptionToShow(dropIfMissing: Bool = false) {
        guard let request = verdictCenter.subscriptionToShow else { return }
        if let subscription = subscriptionStore.subscriptions.first(where: { $0.id == request.subscriptionId }) {
            verdictCenter.subscriptionToShow = nil
            withAnimation(Motion.unlessReduced(Motion.touch)) {
                selectedTab = 1
                deepLinkedSubscription = subscription
            }
        } else if dropIfMissing {
            verdictCenter.subscriptionToShow = nil
        }
    }
}

extension Notification.Name {
    static let switchToProfileTab = Notification.Name("switchToProfileTab")
    static let switchToAnalysisTab = Notification.Name("switchToAnalysisTab")
    static let switchToSubscriptionsTab = Notification.Name("switchToSubscriptionsTab")
    static let openSignUpDoor = Notification.Name("openSignUpDoor")
    static let openSignInSheet = Notification.Name("openSignInSheet")
}

#Preview {
    MainTabView()
}
