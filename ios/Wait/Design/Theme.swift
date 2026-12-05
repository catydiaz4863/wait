import SwiftUI
import UIKit

/// Design tokens. Views use these semantic names, never raw hex values,
/// so the palette can be refined in one place. See docs/PRD.md §6.
enum Theme {
    enum Palette {
        static let dustyPink: UInt32 = 0xE9CED5
        static let burgundy: UInt32 = 0x693747
        static let softWhite: UInt32 = 0xFAF5F6
        static let mutedRose: UInt32 = 0xB58B99
        static let darkPlum: UInt32 = 0x30252A
        /// Not in the brand palette: a lifted plum for cards in dark mode.
        static let plumSurface: UInt32 = 0x3D3036
        /// Not in the brand palette: a deeper rose for secondary buttons (white text 5:1+).
        static let roseDeep: UInt32 = 0x8A5A6A
        /// Not in the brand palette: soft pink / lifted plum for unselected chips.
        static let chipLight: UInt32 = 0xF3E4E8
        static let chipDark: UInt32 = 0x4A3A41
    }

    static let background = Color(dynamic(light: Palette.softWhite, dark: Palette.darkPlum))
    static let surface = Color(dynamic(light: 0xFFFFFF, dark: Palette.plumSurface))
    static let text = Color(dynamic(light: Palette.darkPlum, dark: Palette.softWhite))
    static let secondaryText = text.opacity(0.65)

    /// Burgundy in light mode, dusty pink in dark mode
    /// (burgundy on plum is only 1.6:1).
    static let accent = Color(dynamic(light: Palette.burgundy, dark: Palette.dustyPink))
    /// Text/icons placed on top of `accent`.
    static let onAccent = Color(dynamic(light: Palette.softWhite, dark: Palette.darkPlum))
    static let brandSurface = Color(dynamic(light: Palette.dustyPink, dark: Palette.plumSurface))
    /// Unselected chips.
    static let chip = Color(dynamic(light: Palette.chipLight, dark: Palette.chipDark))
    /// Secondary swipe actions ("Tomorrow", "Undo").
    static let secondaryAction = Color(UIColor(hex: Palette.roseDeep))

    static func wordmark(size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
    }
}
