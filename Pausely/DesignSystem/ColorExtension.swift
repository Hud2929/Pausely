import SwiftUI
import UIKit

// MARK: - Color Hex Extension
extension Color {
    init(hex: String) {
        let (r, g, b, a) = HexColor.components(hex)
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    /// One colour for each appearance, written as the palette writes them: `light` on the light look,
    /// `dark` on the dark one. It is a dynamic `UIColor` underneath, so it follows whatever decides the
    /// look where it is drawn: the scene's chosen appearance, or a view's `\.colorScheme`.
    init(light: String, dark: String) {
        self.init(uiColor: UIColor(light: light, dark: dark))
    }

    /// A colour drawn at its own opacity on each look: a hairline needs more on ivory than on ink.
    init(light: String, lightOpacity: Double, dark: String, darkOpacity: Double) {
        self.init(uiColor: UIColor(light: light, lightAlpha: lightOpacity, dark: dark, darkAlpha: darkOpacity))
    }
}

extension UIColor {
    /// A palette colour as UIKit's own parts need it (bars, switches, a typed-in field, the privacy
    /// cover): built here, not from a SwiftUI colour, so a colour with an opacity stays dynamic.
    convenience init(light: String, dark: String, alpha: CGFloat = 1) {
        self.init(light: light, lightAlpha: alpha, dark: dark, darkAlpha: alpha)
    }

    /// The same, with an opacity of its own on each look.
    convenience init(light: String, lightAlpha: CGFloat, dark: String, darkAlpha: CGFloat) {
        let light = UIColor(palette: light, alpha: lightAlpha)
        let dark = UIColor(palette: dark, alpha: darkAlpha)
        self.init { traits in traits.userInterfaceStyle == .dark ? dark : light }
    }

    /// A palette value, "#RRGGBB" (or "#RGB", "#AARRGGBB"), in sRGB, read as `Color(hex:)` reads it.
    convenience init(palette hex: String, alpha: CGFloat = 1) {
        let (r, g, b, a) = HexColor.components(hex)
        self.init(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255 * alpha)
    }
}

/// The channels of a hex colour, 0 to 255 each.
private enum HexColor {
    static func components(_ hex: String) -> (UInt64, UInt64, UInt64, UInt64) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        switch hex.count {
        case 3: // RGB (12-bit)
            return ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17, 255)
        case 6: // RGB (24-bit)
            return (int >> 16, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8: // ARGB (32-bit)
            return (int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF, int >> 24)
        default:
            return (1, 1, 0, 1)
        }
    }
}
