import SwiftUI
import UIKit

/// Design tokens. Views use these semantic names, never raw hex values, so every
/// theme shares the same views. See docs/PRD.md §6 and "Appearance" in ios/README.md.
///
/// The colors come from the theme and contrast picked in Settings → Appearance
/// (4 themes × Regular / High = 8 looks). wait. is light-only.
/// Views read these inside `body`; the tokens live on an @Observable, so a change
/// redraws every screen at once.
///
/// How the colors are spread (about 60 / 30 / 10):
/// - 60: `background`, `surface`, white space.
/// - 30: `primarySoft` / `surfaceSecondary`, the theme's soft base (chips, tiles, to-do blocks).
/// - 10: `primary` for branding and anything I can tap or that's selected;
///   `complementary` for calm highlights (Up next, list icons, "while you're there"
///   lines, today in the calendar). It never means done, urgent or a conflict:
///   those are the status colors below, which don't change with the theme.
enum Theme {
    private static var tokens: Tokens { ThemeSettings.shared.tokens }

    // MARK: Theme tokens

    static var background: Color { Color(hex: tokens.background) }
    static var surface: Color { Color(hex: tokens.surface) }
    /// Unselected chips, tiles, ring tracks.
    static var surfaceSecondary: Color { Color(hex: tokens.surfaceSecondary) }
    /// The deep signature color: the brand, buttons, selected things, links.
    static var primary: Color { Color(hex: tokens.primary) }
    static var onPrimary: Color { Color(hex: tokens.onPrimary) }
    /// The soft signature color.
    static var primarySoft: Color { Color(hex: tokens.primarySoft) }
    static var onPrimarySoft: Color { Color(hex: tokens.onPrimarySoft) }
    /// The second signature color, for highlights.
    static var complementary: Color { Color(hex: tokens.complementary) }
    /// A lighter wash of it, for informational cards behind text.
    static var complementarySoft: Color { Color(hex: tokens.complementarySoft) }
    /// Text and icons on `complementary` / `complementarySoft` (and as a quiet accent on white).
    static var onComplementary: Color { Color(hex: tokens.onComplementary) }
    static var text: Color { Color(hex: tokens.text) }
    static var secondaryText: Color { Color(hex: tokens.secondaryText) }
    static var border: Color { Color(hex: tokens.border) }
    /// 3:1 against the page: fields, outlines of controls.
    static var strongBorder: Color { Color(hex: tokens.strongBorder) }
    /// Icons that aren't buttons.
    static var icon: Color { Color(hex: tokens.icon) }
    static var activeNavigation: Color { Color(hex: tokens.activeNavigation) }
    static var inactiveNavigation: Color { Color(hex: tokens.inactiveNavigation) }
    /// Secondary swipe actions ("Tomorrow", "Undo"); white text on it.
    static var secondaryAction: Color { Color(hex: tokens.secondaryAction) }

    /// Text fields' edge: soft in Regular, 3:1+ in High contrast.
    static var inputBorder: Color { isHighContrast ? strongBorder : border }
    /// An outline added in High contrast only, so chips, tiles and pills keep a
    /// visible edge without color. Clear in Regular.
    static var outline: Color { isHighContrast ? strongBorder : .clear }
    static var isHighContrast: Bool { ThemeSettings.shared.contrast == .high }

    // MARK: Status colors (the same in every theme)

    static var success: Color { Color(hex: tokens.status.success) }
    static var warning: Color { Color(hex: tokens.status.warning) }
    static var error: Color { Color(hex: tokens.status.error) }
    /// Has to happen / can't miss.
    static var urgent: Color { Color(hex: tokens.status.urgent) }
    /// "Maybe" plans.
    static var tentative: Color { Color(hex: tokens.status.tentative) }
    static var disabled: Color { Color(hex: tokens.status.disabled) }
    /// The red "now" line in Today and the calendar.
    static var now: Color { Color(hex: tokens.status.now) }

    static func wordmark(size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    // MARK: - Themes

    enum Contrast: String, CaseIterable, Identifiable {
        case regular, high

        var id: String { rawValue }
        var label: String { self == .regular ? "Regular" : "High contrast" }
    }

    /// Raw values are the names saved before the themes were renamed, so an
    /// earlier pick carries over.
    enum Name: String, CaseIterable, Identifiable {
        case roseMatcha = "rose"
        case oliveHoney = "sage"
        case blueberryMilk = "blue"
        case paperClay = "paper"

        var id: String { rawValue }
        var label: String { spec.label }

        var spec: Spec {
            switch self {
            case .roseMatcha:
                return Spec(label: "Rose & Matcha",
                            soft: 0xE9CED5, complementary: 0xBBC8AE, deep: 0x693747,
                            background: 0xFAF5F6, text: 0x30252A, secondaryText: 0x75616A,
                            border: 0xE4D4DA, complementaryText: 0x283D25,
                            high: .init(background: 0xFFF8FA, deep: 0x502034, text: 0x211019,
                                        secondaryText: 0x58404B, border: 0x9D7886))
            case .oliveHoney:
                return Spec(label: "Olive & Honey",
                            soft: 0xD5E2D2, complementary: 0xDFC79B, deep: 0x3E5948,
                            background: 0xF4F6F1, text: 0x28332B, secondaryText: 0x606E62,
                            border: 0xD5DED3, complementaryText: 0x503B1C,
                            high: .init(background: 0xF7FAF4, deep: 0x234532, text: 0x14271A,
                                        secondaryText: 0x405747, border: 0x7B9380))
            case .blueberryMilk:
                // Secondary text proposed as #606D80: 4.46:1 on chips, just under AA.
                // #5B6779 is the same slate blue a shade deeper (4.87:1).
                return Spec(label: "Blueberry Milk",
                            soft: 0xD4DFED, complementary: 0xE9CED5, deep: 0x454D78,
                            background: 0xF2F5F9, text: 0x293442, secondaryText: 0x5B6779,
                            border: 0xD4DDE8, complementaryText: 0x693747,
                            high: .init(background: 0xF5F8FC, deep: 0x30385F, text: 0x152438,
                                        secondaryText: 0x40546D, border: 0x7B91AE))
            case .paperClay:
                // Ivory proposed as #F5F2EC: 1.06:1 against white, so chips and tiles
                // disappeared. #EBE5DA is the same warm ivory, a little deeper.
                return Spec(label: "Paper & Clay",
                            soft: 0xEBE5DA, complementary: 0xD9B3A2, deep: 0x424240,
                            background: 0xFAFAF8, text: 0x292927, secondaryText: 0x686864,
                            border: 0xDEDEDA, complementaryText: 0x56382D,
                            high: .init(background: 0xFFFFFF, deep: 0x171717, text: 0x101010,
                                        secondaryText: 0x454545, border: 0x858585))
            }
        }
    }

    /// A theme as designed: three signature colors and its neutrals.
    struct Spec: Equatable {
        struct High: Equatable {
            let background, deep, text, secondaryText, border: UInt32
        }

        let label: String
        let soft, complementary, deep: UInt32
        let background, text, secondaryText, border, complementaryText: UInt32
        let high: High
        let surface: UInt32 = 0xFFFFFF

        /// The three swatches shown in Settings.
        var signature: [UInt32] { [soft, complementary, deep] }
    }

    /// Status colors. Muted to sit with every theme; deeper in High contrast.
    struct Status: Equatable {
        let success, warning, error, urgent, tentative, disabled, now: UInt32

        static let regular = Status(success: 0x3D7354, warning: 0x8A5A12, error: 0xA8323E,
                                    urgent: 0x9A4A2E, tentative: 0x66647C, disabled: 0x9B9B9B, now: 0xC23B3B)
        static let high = Status(success: 0x23503A, warning: 0x664000, error: 0x841C28,
                                 urgent: 0x76341C, tentative: 0x4A485E, disabled: 0x737373, now: 0x9E1F1F)
    }

    /// Every token, worked out from a theme at a contrast.
    struct Tokens: Equatable {
        let background, surface, surfaceSecondary, primary, onPrimary, primarySoft, onPrimarySoft: UInt32
        let complementary, complementarySoft, onComplementary: UInt32
        let text, secondaryText, border, strongBorder, icon: UInt32
        let activeNavigation, inactiveNavigation, secondaryAction: UInt32
        let status: Status

        static func make(_ name: Name, _ contrast: Contrast) -> Tokens {
            let s = name.spec
            let high = contrast == .high
            let primary = high ? s.high.deep : s.deep
            let text = high ? s.high.text : s.text
            let secondaryText = high ? s.high.secondaryText : s.secondaryText
            let border = high ? s.high.border : s.border
            // Complementary text darkened 35% toward black in High contrast: 7:1+ on its color.
            let onComplementary = high ? mix(s.complementaryText, 0x000000, 0.35) : s.complementaryText
            return Tokens(
                background: high ? s.high.background : s.background,
                surface: s.surface,
                // Lighter in High contrast so secondary text on it reaches 7:1; an outline marks it instead.
                surfaceSecondary: mix(s.soft, 0xFFFFFF, high ? 0.7 : 0.45),
                primary: primary,
                onPrimary: 0xFFFFFF,
                primarySoft: s.soft,
                onPrimarySoft: text,
                complementary: s.complementary,
                complementarySoft: mix(s.complementary, 0xFFFFFF, 0.6),
                onComplementary: onComplementary,
                text: text,
                secondaryText: secondaryText,
                border: border,
                strongBorder: high ? mix(s.high.border, s.high.text, 0.35) : mix(s.border, s.secondaryText, 0.7),
                icon: high ? text : secondaryText,
                activeNavigation: primary,
                inactiveNavigation: secondaryText,
                secondaryAction: mix(primary, secondaryText, 0.5),
                status: high ? .high : .regular)
        }
    }

    // MARK: - Color math

    /// `a` moved `amount` of the way to `b`, channel by channel.
    static func mix(_ a: UInt32, _ b: UInt32, _ amount: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    /// WCAG 2 contrast ratio, 1…21.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func linear(_ shift: UInt32) -> Double {
                let v = Double((hex >> shift) & 0xFF) / 255
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// The theme and contrast I picked, remembered on this phone (UserDefaults,
/// like the rest of wait.'s preferences). New: Rose & Matcha, Regular.
@Observable
final class ThemeSettings {
    static let shared = ThemeSettings()

    /// Keys kept from the first version of themes, so earlier picks carry over.
    private static let nameKey = "themeName"
    private static let contrastKey = "themeMoreContrast"
    private let defaults: UserDefaults

    var choice: Theme.Name {
        didSet {
            defaults.set(choice.rawValue, forKey: Self.nameKey)
            tokens = .make(choice, contrast)
        }
    }
    var contrast: Theme.Contrast {
        didSet {
            defaults.set(contrast == .high, forKey: Self.contrastKey)
            tokens = .make(choice, contrast)
        }
    }
    private(set) var tokens: Theme.Tokens

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let choice = defaults.string(forKey: Self.nameKey).flatMap(Theme.Name.init) ?? .roseMatcha
        let contrast: Theme.Contrast = defaults.bool(forKey: Self.contrastKey) ? .high : .regular
        self.choice = choice
        self.contrast = contrast
        tokens = .make(choice, contrast)
    }
}

/// UIKit pieces SwiftUI doesn't color: the tab bar's unselected items.
enum Chrome {
    static func apply() {
        let inactive = UIColor(Theme.inactiveNavigation)
        UITabBar.appearance().unselectedItemTintColor = inactive
        // The appearance proxy only reaches new tab bars; update the live one too.
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { tabBars(in: window).forEach { $0.unselectedItemTintColor = inactive } }
        }
    }

    private static func tabBars(in view: UIView) -> [UITabBar] {
        if let bar = view as? UITabBar { return [bar] }
        return view.subviews.flatMap(tabBars)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(UIColor(hex: hex))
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
