import SwiftUI
import UIKit

/// Design tokens. Views use these semantic names, never raw hex values,
/// so the palette can be changed in one place. See docs/PRD.md §6.
///
/// The colors come from the theme I picked in Settings (rose, sage, blue, paper),
/// in regular or higher contrast. Each theme is a light palette; dark mode is
/// made from the same colors (its text color becomes the background).
/// Views read these inside `body`, so changing the theme redraws them.
enum Theme {
    static var background: Color { color(\.background) }
    static var surface: Color { color(\.surface) }
    static var text: Color { color(\.text) }
    static var secondaryText: Color { color(\.secondaryText) }
    /// The theme's deep color in light mode, its soft color in dark mode.
    static var accent: Color { color(\.accent) }
    /// Text/icons placed on top of `accent`.
    static var onAccent: Color { color(\.onAccent) }
    static var brandSurface: Color { color(\.brandSurface) }
    /// Unselected chips.
    static var chip: Color { color(\.chip) }
    /// Secondary swipe actions ("Tomorrow", "Undo").
    static var secondaryAction: Color { color(\.secondaryAction) }
    static var border: Color { color(\.border) }

    static func wordmark(size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    /// A token in the current theme, following light/dark mode and contrast.
    /// "More contrast" in Settings or iOS's Increase Contrast picks the high palette.
    private static func color(_ token: KeyPath<Tokens, UInt32>) -> Color {
        let choice = ThemeSettings.shared.choice
        let moreContrast = ThemeSettings.shared.moreContrast
        return Color(UIColor { traits in
            let high = moreContrast || traits.accessibilityContrast == .high
            let palette = high ? choice.high : choice.regular
            let tokens = traits.userInterfaceStyle == .dark ? Tokens.dark(palette) : Tokens.light(palette, airy: high)
            return UIColor(hex: tokens[keyPath: token])
        })
    }

    // MARK: - Palettes

    /// One theme at one contrast, as designed.
    struct Palette: Equatable {
        let background, surface, primary, accent, muted, text, secondaryText, border: UInt32
    }

    enum Name: String, CaseIterable, Identifiable {
        case rose, sage, blue, paper

        var id: String { rawValue }
        var label: String { rawValue.capitalized }

        var regular: Palette {
            switch self {
            case .rose: return Palette(background: 0xFAF5F6, surface: 0xFFFFFF, primary: 0x693747, accent: 0xE9CED5,
                                       muted: 0xB58B99, text: 0x30252A, secondaryText: 0x75616A, border: 0xE4D4DA)
            case .sage: return Palette(background: 0xF4F6F1, surface: 0xFFFFFF, primary: 0x3E5948, accent: 0xD5E2D2,
                                       muted: 0x8FA68F, text: 0x28332B, secondaryText: 0x606E62, border: 0xD5DED3)
            case .blue: return Palette(background: 0xF2F5F9, surface: 0xFFFFFF, primary: 0x3F5675, accent: 0xD4DFED,
                                       muted: 0x8EA4BF, text: 0x293442, secondaryText: 0x606D80, border: 0xD4DDE8)
            case .paper: return Palette(background: 0xFAFAF8, surface: 0xFFFFFF, primary: 0x424240, accent: 0xEBEBE7,
                                        muted: 0xA3A39D, text: 0x292927, secondaryText: 0x686864, border: 0xDEDEDA)
            }
        }

        var high: Palette {
            switch self {
            case .rose: return Palette(background: 0xFFF7F9, surface: 0xFFFFFF, primary: 0x502034, accent: 0xE9CED5,
                                       muted: 0x96566D, text: 0x211019, secondaryText: 0x58404B, border: 0x9D7886)
            case .sage: return Palette(background: 0xF7FAF4, surface: 0xFFFFFF, primary: 0x234532, accent: 0xD5E2D2,
                                       muted: 0x57765C, text: 0x14271A, secondaryText: 0x405747, border: 0x7B9380)
            case .blue: return Palette(background: 0xF5F8FC, surface: 0xFFFFFF, primary: 0x233F65, accent: 0xD4DFED,
                                       muted: 0x58769A, text: 0x152438, secondaryText: 0x40546D, border: 0x7B91AE)
            case .paper: return Palette(background: 0xFFFFFF, surface: 0xFFFFFF, primary: 0x171717, accent: 0xE8E8E8,
                                        muted: 0x737373, text: 0x101010, secondaryText: 0x454545, border: 0x858585)
            }
        }
    }

    /// What the views use, worked out from a palette for light or dark mode.
    struct Tokens: Equatable {
        let background, surface, text, secondaryText, accent, onAccent, brandSurface, chip, secondaryAction, border: UInt32

        /// `airy` (more contrast): the soft colors are lifted most of the way to white,
        /// so the deep accent and dark text stand out against them.
        static func light(_ p: Palette, airy: Bool = false) -> Tokens {
            Tokens(background: airy ? mix(p.background, 0xFFFFFF, 0.6) : p.background,
                   surface: p.surface, text: p.text, secondaryText: p.secondaryText,
                   accent: p.primary, onAccent: airy ? 0xFFFFFF : p.background,
                   brandSurface: airy ? mix(p.accent, 0xFFFFFF, 0.55) : p.accent,
                   chip: mix(p.accent, 0xFFFFFF, airy ? 0.7 : 0.45),
                   secondaryAction: mix(p.primary, p.muted, airy ? 0.15 : 0.35), border: p.border)
        }

        /// The text color becomes the background, lifted a little for cards; the soft
        /// accent becomes the accent (the deep one is too dark to read on it).
        static func dark(_ p: Palette) -> Tokens {
            let surface = mix(p.text, 0xFFFFFF, 0.08)
            return Tokens(background: p.text, surface: surface, text: p.background,
                          secondaryText: mix(p.background, p.text, 0.32),
                          accent: p.accent, onAccent: p.text, brandSurface: surface,
                          chip: mix(p.text, 0xFFFFFF, 0.14),
                          secondaryAction: mix(p.primary, p.muted, 0.35), border: mix(p.text, 0xFFFFFF, 0.2))
        }
    }

    /// `a` moved `amount` of the way to `b`, channel by channel.
    static func mix(_ a: UInt32, _ b: UInt32, _ amount: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }
}

/// The theme I picked, remembered on this phone.
@Observable
final class ThemeSettings {
    static let shared = ThemeSettings()

    private static let choiceKey = "themeName"
    private static let contrastKey = "themeMoreContrast"
    private static let appearanceKey = "themeAppearance"
    private let defaults: UserDefaults

    var choice: Theme.Name {
        didSet { defaults.set(choice.rawValue, forKey: Self.choiceKey) }
    }
    var moreContrast: Bool {
        didSet { defaults.set(moreContrast, forKey: Self.contrastKey) }
    }
    /// Light by default: the dark versions are all one color.
    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Self.appearanceKey) }
    }

    enum Appearance: String, CaseIterable, Identifiable {
        case light, dark, phone

        var id: String { rawValue }
        var label: String {
            switch self {
            case .light: return "Light"
            case .dark: return "Dark"
            case .phone: return "Like my phone"
            }
        }
        /// Nil follows the phone's setting.
        var scheme: ColorScheme? {
            switch self {
            case .light: return .light
            case .dark: return .dark
            case .phone: return nil
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        choice = defaults.string(forKey: Self.choiceKey).flatMap(Theme.Name.init) ?? .rose
        moreContrast = defaults.bool(forKey: Self.contrastKey)
        appearance = defaults.string(forKey: Self.appearanceKey).flatMap(Appearance.init) ?? .light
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
