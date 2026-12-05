import SwiftUI
import UIKit

/// The app's colours, for the widget. The extension doesn't compile the
/// app's `DesignSystem`, so the hex values are copied from
/// `Theme.Colors` on purpose. **Keep the two in sync.**
enum WidgetPalette {
    static let background = Color(light: 0xF6F5F2, dark: 0x15151A)
    static let surface = Color(light: 0xFFFFFF, dark: 0x1F1F26)
    static let accent = Color(light: 0x006699, dark: 0x2BA0C7)
    static let income = Color(light: 0x2FA36B, dark: 0x46C088)
    static let expense = Color(light: 0xE0654B, dark: 0xF0775C)
    /// The wants orange, which the dashboard bar also uses from 90%.
    static let warning = Color(light: 0xF58220, dark: 0xF89F47)

    /// The achievement metals, from `Theme.Colors.tier*`.
    static func tier(_ raw: String) -> Color {
        switch raw {
        case "gold": return Color(light: 0x9A7412, dark: 0xE3B84A)
        case "silver": return Color(light: 0x6F7B86, dark: 0xB4BEC7)
        default: return Color(light: 0xA0622D, dark: 0xD08A4E)
        }
    }

    /// A category's own colour, from its stored `#RRGGBB`. Grey if it
    /// doesn't parse, as `CategoryBudgetBreakdown` defaults.
    static func category(_ hex: String) -> Color {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            return Color(light: 0x9E9E9E, dark: 0x9E9E9E)
        }
        return Color(light: value, dark: value)
    }

    /// The bar's colour for a budget state: the dashboard's rule. It's blue
    /// with room left, orange from 90% or with a category over, and red
    /// once the month is over.
    static func color(for status: WidgetBudget.Status) -> Color {
        switch status {
        case .noPlan: return .secondary
        case .onTrack: return accent
        case .nearLimit, .categoriesOver: return warning
        case .over: return expense
        }
    }
}

private extension Color {
    /// A colour that follows light and dark mode, from two `0xRRGGBB` values.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}
