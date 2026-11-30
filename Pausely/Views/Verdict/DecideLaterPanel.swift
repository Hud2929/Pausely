import SwiftUI

/// "Decide later", asked when: in place of the verdict's answers, up to three times Pausely can ask
/// again before the renewal, and a plain close. A time chosen is one local reminder
/// (`ReminderPlanner`), and the panel then says when it will come.
struct DecideLaterPanel: View {
    let subscription: Subscription
    let renewal: Date
    let choices: [DecideLater.Choice]
    /// Closes the verdict, as "Decide later" always did.
    let onClose: () -> Void

    private var notifications = NotificationManager.shared
    @State private var chosen: DecideLater.Choice?
    @State private var isAsking = false

    init(subscription: Subscription, renewal: Date, choices: [DecideLater.Choice], onClose: @escaping () -> Void) {
        self.subscription = subscription
        self.renewal = renewal
        self.choices = choices
        self.onClose = onClose
    }

    /// The times "Decide later" can offer for this charge, or none: then it only closes, as it did
    /// before. None when iOS won't show a reminder (refused, or every place to show one is off), when
    /// renewal reminders are off for it or everywhere, or when it is already kept.
    @MainActor
    static func choices(for sub: Subscription, renewal: (date: Date, isTrialEnd: Bool)?, kept: Set<String>,
                        now: Date = Date()) -> [DecideLater.Choice] {
        let notifications = NotificationManager.shared
        guard let renewal, notifications.status != .denied,
              !(notifications.isAuthorized && notifications.delivery == .hidden),
              sub.notifyBeforeDays > 0, ReminderScheduler.preferences.renewals,
              !kept.contains(RenewalDecisions.key(sub.id, renewal.date)) else { return [] }
        return DecideLater.choices(now: now, renewal: renewal.date)
    }

    var body: some View {
        VStack(spacing: 10) {
            if let chosen {
                Text(verbatim: L10n.string("Pausely will ask you again on \(L10n.day(chosen.askAt, weekday: true)) at \(time(chosen.askAt))."))
                    .font(.body)
                    .foregroundStyle(Color.inkText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("decideLaterConfirmation")
                Button { onClose() } label: { Text("Done") }
                    .buttonStyle(.ink)
                    .accessibilityIdentifier("decideLaterDoneButton")
            } else {
                Text("When should Pausely ask again?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.inkText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                ForEach(choices, id: \.when) { choice in
                    Button { Task { await choose(choice) } } label: {
                        VStack(spacing: 2) {
                            Text(verbatim: title(choice.when))
                            Text(verbatim: L10n.day(choice.askAt, weekday: true))
                                .font(.footnote)
                                .foregroundStyle(Color.inkTextMuted)
                        }
                    }
                    .buttonStyle(.ink(.quiet))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("decideLater_\(choice.when.rawValue)")
                }
                Button { onClose() } label: {
                    Text("Close")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkTextMuted)
                        .frame(maxWidth: .infinity, minHeight: Layout.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("decideLaterCloseButton")
            }
        }
        .disabled(isAsking)
    }

    /// The verdict's line about waiting, from `DecideLater.waitingLine`.
    static func text(_ line: DecideLater.WaitingLine) -> String {
        switch line {
        case .costOfWaiting(let since, let charged, let currency, let converted):
            let amount = MoneyFormat.total(charged, currency, converted: converted)
            return L10n.string("You first put this off on \(DayText.date(since, locale: L10n.locale)). It has charged \(amount) since.")
        case .nextCharge(let amount, let currency, let on):
            let next = MoneyFormat.string(amount, currency)
            return L10n.string("What you've already paid is spent either way. This decides the next \(next) on \(DayText.date(on, locale: L10n.locale)).")
        }
    }

    /// True when the line about waiting adds up the same charges as "Renewals since": then it is the one shown.
    static func covers(_ waiting: DecideLater.WaitingLine?, renewedTotal: Decimal, currency: String) -> Bool {
        guard case .costOfWaiting(_, let charged, let inCurrency, let converted) = waiting else { return false }
        return !converted && charged == renewedTotal && MoneyFormat.normalizedCode(inCurrency) == MoneyFormat.normalizedCode(currency)
    }

    private func title(_ when: DecideLater.When) -> String {
        switch when {
        case .tomorrow: return L10n.relativeDay(1, capitalized: true)   // the system's own word, in every language
        case .thisWeekend: return L10n.string("This weekend")
        case .dayBeforeRenewal: return L10n.string("The day before it renews")
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))
    }

    /// Asks iOS first if it never has. Refused, nothing is promised: the verdict closes, as before.
    private func choose(_ choice: DecideLater.Choice) async {
        if notifications.status == .notDetermined {
            isAsking = true
            let allowed = await notifications.requestPermission()
            isAsking = false
            guard allowed else { return onClose() }
        }
        DecideLaterLog.shared.record(DecideLater.Deferral(subscriptionId: subscription.id, deferredOn: Date(),
                                                          askAt: choice.askAt, renewalDay: Calendar.billing.dayStamp(renewal)))
        await ReminderScheduler.shared.reschedule(SubscriptionStore.shared.subscriptions)
        Feel.selection()
        withAnimation(Motion.unlessReduced(Motion.arrive)) { chosen = choice }
    }
}
