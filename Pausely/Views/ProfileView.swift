import StoreKit
import SwiftUI

/// Profile: who is signed in, which plan they are on, and every setting. One list, no cards.
struct ProfileView: View {
    @ObservedObject private var authManager = AuthManager.shared
    @ObservedObject private var paymentManager = PaymentManager.shared
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var customCategories = CustomCategoryStore.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared
    @ObservedObject private var scanner = InboxScanner.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.quickTourController) private var quickTour
    @AppStorage("app_language") private var appLanguage = "system"
    @AppStorage(AppAppearance.key) private var appAppearance = AppAppearance.system.rawValue
    @AppStorage(TallyImporter.waitingVersionKey) private var waitingVersion = 0

    @State private var sheet: Sheet?
    @State private var legalPage: LegalPage?
    @State private var confirmSignOut = false
    /// Pausely Pro as the App Store states it, for someone paying through it. Nil for the free plan and
    /// for Pro given on the account, where there is nothing to manage or refund.
    @State private var plan: StoreKitManager.OwnSubscription?
    /// The column the row icons sit in; it widens with the reader's text size, as the icons do.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 24
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var managingPlan = false
    @State private var requestingRefund = false
    @State private var eligibleWinBack: StoreKitManager.FreeExtensionOffer?

    private enum Sheet: String, Identifiable {
        case paywall, retention, notifications, receipt, currency, privacy, help, export, whatsNew, wrapped, inbox, screenshots, language, appearance, checkIn, cards, categories
        var id: String { rawValue }
    }

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header

                group(nil) {
                    row("doc.text", L10n.string("Savings Receipt"), id: "savingsReceiptButton") { sheet = .receipt }
                    let cardCount = PaymentMethodGrouping.cardCount(in: store.subscriptions)
                    row("creditcard", L10n.string("By payment type"),
                        value: cardCount > 0 ? L10n.number(cardCount) : nil,
                        id: "paymentCardsButton") { sheet = .cards }
                    let categoryCount = customCategories.allCustom(for: store.subscriptions).count
                    row("folder", L10n.string("Your categories"),
                        value: categoryCount > 0 ? L10n.number(categoryCount) : nil,
                        id: "categoriesButton") { sheet = .categories }
                    row("calendar", L10n.string("Your year in subscriptions"), id: "wrappedButton") { sheet = .wrapped }
                    if CheckInCenter.lastMonth() != nil {
                        row("doc.text.magnifyingglass", L10n.string("Monthly check-in"), id: "checkInButton") { sheet = .checkIn }
                    }
                    if FeatureFlags.inboxImportEnabled {
                        let inboxes = scanner.accounts
                        row("envelope",
                            L10n.string("Import from email"),
                            value: inboxes.isEmpty ? nil : (inboxes.count == 1 ? inboxes[0].address : L10n.number(inboxes.count)),
                            id: "inboxImportButton") { sheet = .inbox }
                    }
                    row("photo.on.rectangle.angled", L10n.string("Import from screenshots"), id: "screenshotImportButton") { sheet = .screenshots }
                    row("arrow.up.forward.app", L10n.string("Apple subscriptions"), id: "importFromAppStoreButton", last: true) {
                        if let url = CancelHelp.applesSubscriptions { openURL(url) }
                    }
                }

                if paymentManager.isPremium, let plan {
                    planGroup(plan)
                }

                group(L10n.string("Settings")) {
                    VStack(spacing: 0) {
                        row("bell", L10n.string("Notifications"), id: "notificationsSettingsButton") { sheet = .notifications }
                        row("dollarsign.circle", L10n.string("Currency"), value: currencyManager.selectedCurrency,
                            id: "currencySettingsButton") { sheet = .currency }
                        row("globe", L10n.string("Language"), value: LanguageSettingsView.displayName(for: appLanguage),
                            id: "languageSettingsButton") { sheet = .language }
                        row("circle.lefthalf.filled", L10n.string("Appearance"), value: AppAppearance(stored: appAppearance).title,
                            id: "appearanceSettingsButton") { sheet = .appearance }
                    }
                    .id(QuickTour.Target.profileSettings)
                    .quickTourTarget(.profileSettings)
                    row("square.and.arrow.up", L10n.string("Export your list"), id: "exportDataButton") { sheet = .export }
                    row("lock", L10n.string("Privacy & security"), id: "privacySecurityButton") { sheet = .privacy }
                    row("questionmark.circle", L10n.string("Help & support"), id: "helpSupportButton", last: true) { sheet = .help }
                }

                group(L10n.string("About")) {
                    row("sparkles", L10n.string("What's new"), value: version, id: "whatsNewButton") { sheet = .whatsNew }
                    row("map", L10n.string("Quick tour"), id: "quickTourButton") { quickTour?.start(returningTo: 3) }
                    row("doc.plaintext", L10n.string("Terms of Service"), id: "termsButton") { legalPage = .terms }
                    row("hand.raised", L10n.string("Privacy Policy"), id: "privacyPolicyButton", last: true) { legalPage = .privacy }
                }

                // As wide as its words, so the question comes up from them and not from the
                // middle of an empty row. Hidden in local-only guest mode (no cloud session).
                if !authManager.isGuest {
                    Button { confirmSignOut = true } label: {
                        Text("Sign out")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.due)
                            .tapArea(.leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("signOutButton")
                    .asksFirst(Text("Sign out of Pausely?"), isPresented: $confirmSignOut,
                               message: Text("Your data is saved and will be here when you return.")) {
                        Button("Sign out", role: .destructive) { Task { await authManager.signOut() } }
                        Button("Cancel", role: .cancel) {}
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 28)
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .readableScroll()
        .quickTourScroll(for: [.profileSettings]) { $0 }
        .inkScreen()
        .task(id: paymentManager.currentTier) {
            await refreshPlanState()
        }
        // Apple's own sheets: changing or cancelling the plan, and asking for money back.
        .manageSubscriptionsSheet(isPresented: $managingPlan)
        .refundRequestSheet(for: plan?.transactionId ?? 0, isPresented: $requestingRefund)
        .onChange(of: managingPlan) { _, presented in
            if !presented {
                Task {
                    await PaymentManager.shared.updateCurrentEntitlements()
                    await refreshPlanState()
                }
            }
        }
        .onChange(of: sheet) { previous, current in
            if previous == .retention && current == nil {
                Task { await refreshPlanState() }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .paywall: StoreKitUpgradeView(trigger: profilePaywallTrigger)
            case .retention: PauselyRetentionSheet(isTrial: plan?.isTrial ?? false, isManaging: true)
            case .notifications: NotificationsSettingsView()
            case .receipt: SavingsReceiptView()
            case .currency: CurrencySettingsView()
            case .privacy: PrivacySecurityView()
            case .help: HelpSupportView()
            case .export: ExportDataView()
            case .whatsNew: WhatsNewSheet()
            case .wrapped: SubscriptionWrappedView(subscriptions: store.tracked)
            case .inbox: InboxImportView()
            case .screenshots: ScreenshotImportView()
            case .language: LanguageSettingsView()
            case .appearance: AppearanceSettingsView()
            case .checkIn: MonthlyCheckInView()
            case .cards: PaymentCardsView().presentationSizing(.page)
            case .categories: CategoriesView().presentationSizing(.page)
            }
        }
        .sheet(item: $legalPage) { $0.view }
    }

    // MARK: - Who and which plan

    /// The page's title: the name the person gave, when the account has one (Apple hands one over
    /// at the first sign-in), and "Profile" for an account made with an address. It used to make a
    /// name out of the address: "Jane.Doe", and for an address Apple hides, a run of letters.
    nonisolated static func title(for user: User?) -> String {
        user?.fullName ?? L10n.string("Profile")
    }

    /// Who the header names. A demo launch has nobody signed in, so no capture had ever shown the
    /// header a person with an account sees: `--demo-account` (DEBUG) puts one there, with an
    /// address only, as most accounts are, or with `=named` a name as well.
    private var shownUser: User? {
        #if DEBUG
        if let kind = LaunchFlag.value(of: "--demo-account") { return Self.demoAccount(kind) }
        #endif
        return authManager.currentUser
    }

    #if DEBUG
    nonisolated static func demoAccount(_ kind: String) -> User {
        kind == "named" ? User(id: "demo", email: "jane.doe@example.com", firstName: "Jane", lastName: "Doe")
                        : User(id: "demo", email: "jane.doe@longer-company-name.example.co.uk")
    }
    #endif

    private var profilePaywallTrigger: ProFeature? {
        let waiting = waitingVersion >= 0 ? TallyImporter.waitingLines().count : 0
        if waiting > 0 || !paymentManager.hasRoom(in: store.subscriptions) { return .unlimitedSubscriptions }
        if PausePlanCard.yearlySavingsInfo(in: store.subscriptions, currency: currencyManager) != nil { return .pausePlan }
        return nil
    }

    private var freePlanStatusLine: String {
        // Waiting: lines kept for later, and listed ones the free plan holds since Pro ended (FreePlanWatch).
        let waiting = (waitingVersion >= 0 ? TallyImporter.waitingLines().count : 0) + store.onHold.count
        let used = FreeTier.used(by: store.tracked)
        if waiting > 0 {
            return L10n.string("Free plan: \(used) of \(used + waiting) subscriptions tracked (\(waiting) waiting).")
        }
        if FreeTier.isExceeded(by: store.subscriptions) {
            return L10n.string("Free plan: \(used) tracked (free limit is \(FreeTier.subscriptionLimit)).")
        }
        if let info = PausePlanCard.yearlySavingsInfo(in: store.subscriptions, currency: currencyManager) {
            let formatted = MoneyFormat.string(info.amount, info.currency, locale: L10n.locale, wholeUnits: true)
            return L10n.string("Free plan: rotate streaming in Pro to save about \(formatted) a year.")
        }
        if used > 0 {
            return L10n.string("Free plan: \(used) of \(FreeTier.subscriptionLimit) places used.")
        }
        return L10n.string("Free plan: Pausely tracks up to \(FreeTier.subscriptionLimit) subscriptions.")
    }

    private var header: some View {
        let user = shownUser
        let isPro = paymentManager.isPremium
        let guestMode = user?.id == AuthManager.guestUserID
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: guestMode ? L10n.string("On this iPhone") : Self.title(for: user))
                .font(.question(.largeTitle, weight: .bold))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if guestMode {
                Text("No account yet. Everything stays on this iPhone until you back it up.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    Button {
                        NotificationCenter.default.post(name: .openSignUpDoor, object: nil)
                    } label: {
                        Text("Back up with an account")
                    }
                    .buttonStyle(.ink)
                    .accessibilityIdentifier("guestBackupButton")
                    Button {
                        NotificationCenter.default.post(name: .openSignInSheet, object: nil)
                    } label: {
                        Text("I already have an account")
                    }
                    .buttonStyle(.ink(.quiet))
                    .accessibilityIdentifier("guestSignInButton")
                }
                .padding(.top, 10)
            } else if let email = user?.email, !email.isEmpty {
                // The address the account is under: whole, on as many lines as it needs, and
                // never hyphenated (`AddressText`).
                Text(verbatim: AddressText.breakable(email))
                    .font(.subheadline)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(verbatim: email))
            }
            Text(isPro ? L10n.string("Pausely Pro") : freePlanStatusLine)
                .font(.subheadline.weight(isPro ? .semibold : .regular))
                .foregroundStyle(isPro ? Color.gold : Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            if !isPro {
                if let winBack = eligibleWinBack {
                    Button { sheet = .paywall } label: {
                        Text("Welcome back — claim \(winBack.days) more days free")
                    }
                    .buttonStyle(.ink)
                    .padding(.top, 12)
                    .accessibilityIdentifier("profileWinBackButton")
                } else {
                    Button { sheet = .paywall } label: { Text("See Pausely Pro") }
                        .buttonStyle(.ink(.quiet))
                        .padding(.top, 12)
                        .accessibilityIdentifier("upgradePromptCard")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - The plan, for someone paying through the App Store

    /// When it renews or ends, a warning if Apple couldn't charge for it, and Apple's sheets for
    /// managing it and for asking for a refund. Pausely tells people to cancel it if it isn't saving
    /// them more than it costs, so the way to do that is two taps from here.
    private func planGroup(_ plan: StoreKitManager.OwnSubscription) -> some View {
        group(L10n.string("Pausely Pro")) {
            if plan.hasBillingProblem {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    StateMark(state: .due).accessibilityHidden(true)
                    Text("Apple couldn't take the payment for Pausely Pro. Update your payment method to keep it.")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("planBillingProblem")
                Hairline()
            }
            // A free trial has been charged nothing, so there is nothing to refund: Manage ends it.
            // While renewal is active, open the honest protection summary first (with 1-tap Apple Manage);
            // once already set to end, go straight to Apple's sheet.
            row("creditcard", L10n.string("Manage subscription"), value: plan.statusLine(), id: "managePlanButton",
                last: plan.transactionId == nil || plan.isTrial) {
                if plan.willRenew == false {
                    managingPlan = true
                } else {
                    sheet = .retention
                }
            }
            if plan.transactionId != nil, !plan.isTrial {
                row("arrow.uturn.backward", L10n.string("Request a refund"), id: "refundPlanButton", last: true) { requestingRefund = true }
            }
        }
    }

    // MARK: - Rows

    private func group<Content: View>(_ title: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(verbatim: title)
                    .font(.headline)
                    .foregroundStyle(Color.gold)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(.top, 28)
    }

    private func rowTitle(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.body)
            .foregroundStyle(Color.inkText)
            .multilineTextAlignment(.leading)
    }

    private func rowValue(_ value: String) -> some View {
        Text(verbatim: value)
            .font(.body)
            .foregroundStyle(Color.inkTextMuted)
            .multilineTextAlignment(.leading)
    }

    private func row(_ icon: String, _ title: String, value: String? = nil, id: String, last: Bool = false,
                     action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button {
                Feel.selection()
                action()
            } label: {
                HStack(spacing: 14) {
                    // The symbol is above its words at the accessibility text sizes, like every
                    // other mark: beside them, in a column as wide as the text is tall, it left
                    // "Your year in subscriptions" four lines and "What's new" a word to a line.
                    MarkedWords(alignment: .center, spacing: 14) {
                        Image(systemName: icon)
                            .font(.body)
                            .foregroundStyle(Color.gold)
                            .frame(width: MarkPlacement.sitsAbove(largeText: typeSize.isAccessibilitySize) ? nil : iconWidth)
                            .accessibilityHidden(true)
                    } words: {
                        // The value sits beside the title when both fit on one line, and under it when
                        // they do not: at accessibility text sizes ("Same as iP…" was cut short), and for a
                        // long value at any size ("Manage subscription" broke in two beside its date).
                        LineOrStack(spacing: 12, lineSpacing: 2, spread: true) {
                            rowTitle(title)
                            if let value { rowValue(value) }
                        }
                    }
                    RowChevron()
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(id)
            if !last { Hairline() }
        }
    }

    private func refreshPlanState() async {
        #if DEBUG
        if let shown = LaunchFlag.value(of: "--demo-pro") {
            plan = .demo(shown)
            eligibleWinBack = nil
            return
        }
        #endif
        if paymentManager.isPremium {
            plan = await StoreKitManager.shared.ownSubscription(for: paymentManager.currentTier)
            eligibleWinBack = nil
        } else {
            plan = nil
            await StoreKitManager.shared.loadProducts()
            eligibleWinBack = await StoreKitManager.shared.bestEligibleWinBackOffer()?.offer
        }
    }
}

// MARK: - Your year in subscriptions

/// The year on one slip: what the list costs, the biggest line, what was cancelled and what that kept.
/// It states what the current list costs, never what was "spent": Pausely doesn't know what was
/// charged before a subscription was added.
struct SubscriptionWrappedView: View {
    let subscriptions: [Subscription]
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var currencyManager = CurrencyManager.shared

    private var stats: WrappedStats { WrappedStats(subscriptions: subscriptions, events: LifecycleEventLog.shared.events) }
    private var isEmpty: Bool { stats.hasNothingToShow }
    /// The slip pictures for sharing, drawn once when the screen opens (full and privacy-safe without names).
    @State private var pictures: (withoutNames: Image?, whole: Image?) = (nil, nil)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    LeaveButton("Done") { dismiss() }
                    Spacer()
                    if !isEmpty, (pictures.withoutNames != nil || pictures.whole != nil) {
                        Menu {
                            if let image = pictures.withoutNames {
                                ShareLink(item: image,
                                          message: Text(verbatim: ShareSlipFooter.shareMessage),
                                          preview: SharePreview(L10n.string("Your year in subscriptions"), image: image)) {
                                    Label(L10n.string("Share without service names"), systemImage: "person.fill.questionmark")
                                }
                            }
                            if let image = pictures.whole {
                                ShareLink(item: image,
                                          message: Text(verbatim: ShareSlipFooter.shareMessage),
                                          preview: SharePreview(L10n.string("Your year in subscriptions"), image: image)) {
                                    Label(L10n.string("Share"), systemImage: "square.and.arrow.up")
                                }
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.inkText)
                                .frame(width: Layout.tapTarget, height: Layout.tapTarget, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text("Share"))
                    }
                }

                if isEmpty {
                    // Nothing listed and nothing cancelled: a slip of zeros with a share button said
                    // "about $0 a year" as if it were a finding.
                    Text("Nothing to add up yet.")
                        .font(.question(.title))
                        .foregroundStyle(Color.inkText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    Text("Add what you pay for and this page shows what a year of it costs.")
                        .font(.body)
                        .foregroundStyle(Color.inkTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                } else {
                    Text(verbatim: stats.totalCount == 0
                         ? L10n.string("You cancelled \(stats.cancelledCount) this year.")
                         : L10n.string("Your subscriptions cost about \(MoneyFormat.string(stats.yearlyCost, currencyManager.selectedCurrency, locale: L10n.locale, wholeUnits: true)) a year."))
                        .font(.question(.title))
                        .foregroundStyle(Color.inkText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)

                    YearSlip(stats: stats, currency: currencyManager.selectedCurrency)
                        .padding(.top, 24)

                    if let image = pictures.withoutNames {
                        ShareLink(item: image,
                                  message: Text(verbatim: ShareSlipFooter.shareMessage),
                                  preview: SharePreview(L10n.string("Your year in subscriptions"), image: image)) {
                            Label(L10n.string("Share my year"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.ink(.quiet))
                        .padding(.top, 16)
                        .accessibilityIdentifier("wrappedShareBottomButton")
                    }
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .readableScroll()
        .quickTourScroll(for: [.profileSettings]) { $0 }
        .inkScreen()
        .task(id: "\(subscriptions.count)|\(currencyManager.selectedCurrency)") {
            pictures = isEmpty ? (nil, nil)
                : (YearSlip.image(stats: stats, currency: currencyManager.selectedCurrency, hideNames: true),
                   YearSlip.image(stats: stats, currency: currencyManager.selectedCurrency, hideNames: false))
        }
    }
}

/// The printed year. Also what is shared.
private struct YearSlip: View {
    let stats: WrappedStats
    let currency: String
    var hideNames: Bool = false
    var forSharing: Bool = false

    private func money(_ amount: Decimal) -> String {
        MoneyFormat.total(amount, currency, converted: stats.isConverted, locale: L10n.locale)
    }

    var body: some View {
        let kept = SavingsSummary.current()
        PaperSlip(tornTop: true, tornBottom: true) {
            VStack(alignment: .leading, spacing: 12) {
                Wordmark(text: "Pausely \(stats.yearText)")
                Perforation()
                ProofLine(label: L10n.string("Subscriptions"), value: L10n.number(stats.totalCount))
                ProofLine(label: L10n.string("Each month"), value: money(stats.monthlyCost))
                ProofLine(label: L10n.string("Each year"), value: money(stats.yearlyCost), emphasised: true)
                if stats.totalCount > 0 {
                    Perforation()
                    if !hideNames {
                        ProofLine(label: L10n.string("Biggest"), value: stats.topService)
                    }
                    ProofLine(label: L10n.string("Most goes to"), value: SubscriptionCategory.localizedLabel(for: stats.topCategory))
                }
                if stats.cancelledCount > 0 || !kept.isEmpty {
                    Perforation()
                    ProofLine(label: L10n.string("Cancelled this year"), value: L10n.number(stats.cancelledCount))
                    if !kept.isEmpty {
                        // Every cancellation's charges so far, not only this calendar year's: said as that.
                        ProofLine(label: L10n.string("Kept so far"), value: kept.savedSoFarText, emphasised: true)
                            .foregroundStyle(Color.paperKept)
                    }
                }
                if forSharing {
                    ShareSlipFooter()
                }
            }
        }
    }

    @MainActor
    static func image(stats: WrappedStats, currency: String, hideNames: Bool = false) -> Image? {
        let card = YearSlip(stats: stats, currency: currency, hideNames: hideNames, forSharing: true)
            .frame(width: 360).padding(24).background(Color.ink)
            .environment(\.dynamicTypeSize, .large)
            .inTheAppsLanguage()
        let renderer = ImageRenderer(content: card.inTheSharedLook())
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:))
    }
}

/// The numbers on the year slip. Pure: the list, the event history and the day go in.
struct WrappedStats {
    let year: Int
    /// The year the slip counts, as the reader writes it. It is a Gregorian year (the count runs from
    /// 1 January), shown in their digits.
    let yearText: String
    let yearlyCost: Decimal
    let monthlyCost: Decimal
    /// Some of it is charged in another currency, so the two costs are estimates ("≈").
    let isConverted: Bool
    let totalCount: Int
    let cancelledCount: Int
    let topService: String
    let topCategory: String

    /// Nothing is being paid for and nothing was cancelled this year: there is no year to print.
    /// (Everything cancelled is a year worth printing: it costs nothing now and something was kept.)
    var hasNothingToShow: Bool { totalCount == 0 && cancelledCount == 0 }

    init(subscriptions: [Subscription], events: [LifecycleEvent],
         now: Date = Date(), calendar: Calendar = .billing,
         currency: String = CurrencyManager.shared.selectedCurrency, rates: CurrencyRates = CurrencyManager.shared.rates) {
        year = calendar.component(.year, from: now)
        yearText = now.formatted(Date.FormatStyle(locale: L10n.locale, calendar: calendar).year())
        let active = subscriptions.charging
        totalCount = active.count
        // What the current list costs, in the display currency. Pausely doesn't know what was
        // charged before a subscription was added, so the slip never claims an amount "spent".
        yearlyCost = active.annualTotal(in: currency, rates: rates)
        monthlyCost = active.monthlyTotal(in: currency, rates: rates)
        isConverted = active.isConverted(to: currency)
        cancelledCount = Self.cancelledThisYear(events, year: year, calendar: calendar)
        // Compared in one currency; one with no rate is never "the biggest".
        topService = active.max(by: {
            ($0.monthlyCost(in: currency, rates: rates) ?? -1) < ($1.monthlyCost(in: currency, rates: rates) ?? -1)
        })?.name ?? "–"
        // The same grouping Insights uses, so "entertainment" and "Entertainment" are one category.
        topCategory = subscriptions.categoryTotals(in: currency, rates: rates).first?.category ?? "–"
    }

    /// Subscriptions cancelled in `year` and still cancelled, counted from the history. The record's
    /// own "last changed" date moves on any edit or sync, so it says nothing about when it was cancelled.
    static func cancelledThisYear(_ events: [LifecycleEvent], year: Int, calendar: Calendar = .billing) -> Int {
        var latest: [UUID: LifecycleEvent] = [:]
        for event in events where event.kind == .cancelled || event.kind == .reactivated {
            if let seen = latest[event.subscriptionId], seen.date > event.date { continue }
            latest[event.subscriptionId] = event
        }
        return latest.values.filter { $0.kind == .cancelled && calendar.component(.year, from: $0.date) == year }.count
    }
}

#Preview {
    ProfileView()
}
