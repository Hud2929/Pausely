import SwiftUI
import UIKit
import WidgetKit

private func paletteRGB(_ hex: String) -> (Double, Double, Double) {
    var value: UInt64 = 0
    Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&value)
    return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
}

private extension UIColor {
    convenience init(palette hex: String, alpha: CGFloat = 1) {
        let (r, g, b) = paletteRGB(hex)
        self.init(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: alpha)
    }
}

/// Ink and Paper for the widgets, which can't see the app's design system: the same colours (from the
/// shared `Palette`), the serif for the one number, and state shown by a symbol as well as a colour.
extension Color {
    init(palette hex: String) {
        let (r, g, b) = paletteRGB(hex)
        self.init(red: r, green: g, blue: b)
    }

    init(light: String, dark: String) {
        self.init(uiColor: UIColor { traits in
            UIColor(palette: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let widgetInk = Color(light: Palette.inkLight, dark: Palette.ink)
    static let widgetText = Color(light: Palette.textLight, dark: Palette.text)
    static let widgetMuted = Color(light: Palette.textMutedLight, dark: Palette.textMuted)
    /// Hairline between widget sections: fieldEdgeLight @ 0.35 in light (1.48:1 on ivory), oliveShadow @ 0.7 in dark.
    static let widgetLine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(palette: Palette.oliveShadow, alpha: 0.7)
            : UIColor(palette: Palette.fieldEdgeLight, alpha: 0.35)
    })
    /// Charged today or tomorrow.
    static let widgetDue = Color(light: Palette.dueLight, dark: Palette.due)
    /// A few days away (Soft Gold in dark, Royal Sapphire in light; >= 4.5:1 on widgetInk in both).
    static let widgetDecide = Color(light: Palette.goldLight, dark: Palette.gold)
    /// Money kept by cancelling.
    static let widgetKept = Color(light: Palette.keptLight, dark: Palette.kept)
}

/// How near a charge is, as the app shows it: due (today or tomorrow) and soon (within three days)
/// each have a colour and a symbol; anything further is plain.
enum Nearness {
    case due, soon, later

    init(daysAway: Int) {
        self = daysAway <= 1 ? .due : daysAway <= 3 ? .soon : .later
    }

    var symbol: String? {
        switch self {
        case .due: "exclamationmark.circle.fill"
        case .soon: "clock.fill"
        case .later: nil
        }
    }

    var color: Color {
        switch self {
        case .due: .widgetDue
        case .soon: .widgetDecide
        case .later: .widgetMuted
        }
    }
}

/// The day of a charge in words, with its mark: "tomorrow" with an exclamation mark, "in 3 days" with
/// a clock, "Nov 28" plain.
struct DayLabel: View {
    let upcoming: WidgetFeed.Upcoming
    var now: Date = Date()
    var font: Font = .caption.weight(.semibold)

    @Environment(\.locale) private var locale
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let nearness = Nearness(daysAway: upcoming.daysAway)
        HStack(spacing: 4) {
            if let symbol = nearness.symbol {
                Image(systemName: symbol).accessibilityHidden(true)
            }
            Text(verbatim: DayText.text(daysAway: upcoming.daysAway, day: upcoming.day, locale: locale, now: now))
        }
        .font(font)
        .foregroundStyle(renderingMode == .fullColor ? AnyShapeStyle(nearness.color) : AnyShapeStyle(.primary))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Text colours that hold up when iOS takes the widget's background away (tinted and clear Home
/// Screens, StandBy, the Lock Screen): the ink palette in full colour, the system's own styles otherwise.
struct InkText: ViewModifier {
    enum Role { case primary, muted }
    let role: Role
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        switch (role, renderingMode == .fullColor) {
        case (.primary, true): content.foregroundStyle(Color.widgetText)
        case (.muted, true): content.foregroundStyle(Color.widgetMuted)
        case (.primary, false): content.foregroundStyle(.primary)
        case (.muted, false): content.foregroundStyle(.secondary)
        }
    }
}

/// The widget's background and colour scheme: follows the widget's own scheme when `pinnedScheme`
/// is nil ("system"), or pins light/dark when full colour is drawn. Vibrant and tinted modes keep
/// the system's scheme so `.primary` and `.secondary` stay legible over the wallpaper.
struct WidgetGround: ViewModifier {
    let pinnedScheme: ColorScheme?
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        let activePin = renderingMode == .fullColor ? pinnedScheme : nil
        Group {
            if let scheme = activePin {
                content.environment(\.colorScheme, scheme)
            } else {
                content
            }
        }
        .containerBackground(for: .widget) {
            if activePin == .light {
                Color(palette: Palette.inkLight)
            } else if activePin == .dark {
                Color(palette: Palette.ink)
            } else {
                Color.widgetInk
            }
        }
    }
}

extension View {
    func ink(_ role: InkText.Role = .primary) -> some View { modifier(InkText(role: role)) }

    /// The widget's ground: ink, which iOS may remove where it draws its own.
    func inkGround(_ colorScheme: ColorScheme? = nil) -> some View {
        modifier(WidgetGround(pinnedScheme: colorScheme))
    }
}

extension WidgetFeed {
    /// The colour scheme pinned by the app's Appearance setting, or nil to follow the widget's own.
    var widgetColorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    /// The locale a widget speaks: the language chosen in the app (keeping the device's region), or the iPhone's.
    var locale: Locale {
        guard let language, !language.isEmpty else { return .current }
        if let region = Locale.current.region?.identifier, !language.contains("_"), !language.contains("-") {
            return Locale(identifier: "\(language)_\(region)")
        }
        return Locale(identifier: language)
    }

    /// What the widget gallery shows before the person has a list: three made-up lines, named for
    /// kinds of subscription, not for anyone's product.
    static func sample(on today: Date = Date()) -> WidgetFeed {
        let calendar = Calendar.billing
        let locale = Locale.current
        let code = locale.currency?.identifier ?? "USD"
        func money(_ value: String, whole: Bool = false) -> String {
            let amount = Decimal(string: value) ?? 0
            return amount.formatted(.currency(code: code).precision(.fractionLength(whole ? 0 : 2)).locale(locale)) // money-guard: sample
        }
        func days(_ offset: Int) -> [String] {
            [calendar.dayStamp(calendar.date(byAdding: .day, value: offset, to: today) ?? today)]
        }
        var feed = WidgetFeed()
        feed.hasSubscriptions = true
        feed.hasChargingSubscriptions = true
        feed.charges = [
            Charge(id: UUID(), name: String(localized: "Streaming"), amountText: money("15.49"), days: days(1), startsWithTrialEnd: false),
            Charge(id: UUID(), name: String(localized: "Music"), amountText: money("10.99"), days: days(3), startsWithTrialEnd: true),
            Charge(id: UUID(), name: String(localized: "Cloud storage"), amountText: money("2.99"), days: days(12), startsWithTrialEnd: false),
        ]
        feed.monthlyText = money("29.47")
        feed.yearlyText = money("354", whole: true)
        feed.savedSoFarText = money("92.94")
        feed.savedSoFarIsZero = false
        feed.onTrackText = money("239.88")
        feed.cancelledCount = 2
        return feed
    }
}

/// A link that opens one subscription (or its Keep/Cancel verdict when imminent) in the app.
enum WidgetLink {
    static func subscription(_ id: UUID) -> URL? {
        URL(string: "pausely://subscription/manage?id=\(id.uuidString)")
    }

    static func verdict(_ id: UUID) -> URL? {
        URL(string: "pausely://verdict?id=\(id.uuidString)")
    }

    static func destination(for upcoming: WidgetFeed.Upcoming) -> URL? {
        upcoming.daysAway <= 3 ? verdict(upcoming.charge.id) : subscription(upcoming.charge.id)
    }

    static var receipt: URL? {
        URL(string: "pausely://receipt")
    }

    static var pausePlan: URL? {
        URL(string: "pausely://pause-plan")
    }
}
