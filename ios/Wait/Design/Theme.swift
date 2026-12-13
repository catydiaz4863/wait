import SwiftUI
import UIKit

/// Design tokens. Views use these semantic names, never raw hex values, so every
/// theme shares the same views. See docs/PRD.md §6 and "Appearance" in ios/README.md.
///
/// The colors come from the theme, contrast and mode picked in Settings → Appearance
/// (10 themes × Regular / High × Light / Dark). Each theme has its own four looks, from
/// the theme board.
/// Views read these inside `body`; the tokens live on an @Observable, so a change
/// redraws every screen at once, and each color follows light/dark by itself.
///
/// How the colors are spread (about 60 / 30 / 10):
/// - 60: `background`, `surface`, white space.
/// - 30: `primarySoft` / `surfaceSecondary`, the theme's soft base (chips, tiles, to-do blocks).
/// - 10: `primary` for branding and anything I can tap or that's selected;
///   `complementary` for calm highlights (Up next, list icons, "while you're there"
///   lines, today in the calendar). It never means done, urgent or a conflict:
///   those are the status colors below, which don't change with the theme.
enum Theme {
    /// A token from the current light and dark sets, picked by the screen's mode.
    private static func color(_ token: KeyPath<Tokens, UInt32>) -> Color {
        let settings = ThemeSettings.shared
        let light = settings.light[keyPath: token], dark = settings.dark[keyPath: token]
        return Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }

    // MARK: Theme tokens

    static var background: Color { color(\.background) }
    static var surface: Color { color(\.surface) }
    /// Unselected chips, tiles, ring tracks.
    static var surfaceSecondary: Color { color(\.surfaceSecondary) }
    /// The deep signature color: the brand, buttons, selected things, links.
    static var primary: Color { color(\.primary) }
    static var onPrimary: Color { color(\.onPrimary) }
    /// The soft signature color.
    static var primarySoft: Color { color(\.primarySoft) }
    static var onPrimarySoft: Color { color(\.onPrimarySoft) }
    /// The second signature color, for highlights.
    static var complementary: Color { color(\.complementary) }
    /// A lighter wash of it, for informational cards behind text.
    static var complementarySoft: Color { color(\.complementarySoft) }
    /// Text and icons on `complementary` / `complementarySoft` (and as a quiet accent on white).
    static var onComplementary: Color { color(\.onComplementary) }
    static var text: Color { color(\.text) }
    static var secondaryText: Color { color(\.secondaryText) }
    static var border: Color { color(\.border) }
    /// 3:1 against the page: fields, outlines of controls.
    static var strongBorder: Color { color(\.strongBorder) }
    /// Icons that aren't buttons.
    static var icon: Color { color(\.icon) }
    static var activeNavigation: Color { color(\.activeNavigation) }
    static var inactiveNavigation: Color { color(\.inactiveNavigation) }
    /// Secondary swipe actions ("Tomorrow", "Undo"); white text on it.
    static var secondaryAction: Color { color(\.secondaryAction) }

    /// Text fields' edge: soft in Regular, 3:1+ in High contrast.
    static var inputBorder: Color { isHighContrast ? strongBorder : border }
    /// An outline added in High contrast only, so chips, tiles and pills keep a
    /// visible edge without color. Clear in Regular.
    static var outline: Color { isHighContrast ? strongBorder : .clear }
    static var isHighContrast: Bool { ThemeSettings.shared.contrast == .high }

    // MARK: Status colors (the same in every theme)

    static var success: Color { color(\.status.success) }
    static var warning: Color { color(\.status.warning) }
    static var error: Color { color(\.status.error) }
    /// Has to happen / can't miss.
    static var urgent: Color { color(\.status.urgent) }
    /// "Maybe" plans.
    static var tentative: Color { color(\.status.tentative) }
    static var disabled: Color { color(\.status.disabled) }
    /// The red "now" line in Today and the calendar.
    static var now: Color { color(\.status.now) }
    /// Swipe "Done" / "Drop": white labels on them, so mid-tone in light and dark.
    static var doneAction: Color { color(\.status.doneAction) }
    static var dropAction: Color { color(\.status.dropAction) }

    static func wordmark(size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    // MARK: - Themes

    enum Mode: String, CaseIterable, Identifiable {
        case light, dark, phone

        var id: String { rawValue }
        var label: String {
            switch self {
            case .light: return "Light"
            case .dark: return "Dark"
            case .phone: return "Auto"
            }
        }
        /// Nil follows the phone.
        var scheme: ColorScheme? {
            switch self {
            case .light: return .light
            case .dark: return .dark
            case .phone: return nil
            }
        }
    }

    enum Contrast: String, CaseIterable, Identifiable {
        case regular, high

        var id: String { rawValue }
        var label: String { self == .regular ? "Regular" : "High contrast" }
    }

    /// The themes. Some raw values are names saved by earlier versions, so an earlier pick
    /// carries over to the closest new theme: rose → Rose Garden, sage → Emerald & Honey,
    /// blue → Velvet Dusk, paper → Pure.
    enum Name: String, CaseIterable, Identifiable {
        case midnightBrass = "midnight"
        case autumnEmber = "autumn"
        case roseGarden = "rose"
        case velvetDusk = "blue"
        case emeraldHoney = "sage"
        case darkTropic = "tropic"
        case sugarTide = "sugar"
        case peonyCream = "peony"
        case pure = "paper"
        case obsidian = "obsidian"

        var id: String { rawValue }
        var label: String { spec.label }

        /// The home screen icon in this theme's colors (nil = the main one, Rose Garden).
        /// New names ("Icon-…", not the first "AppIcon-…"): iPhone keeps showing the
        /// picture it saved for a name, and the icons changed to one version each.
        var iconName: String? {
            switch self {
            case .roseGarden: return nil
            case .midnightBrass: return "Icon-MidnightBrass"
            case .autumnEmber: return "Icon-AutumnEmber"
            case .velvetDusk: return "Icon-VelvetDusk"
            case .emeraldHoney: return "Icon-EmeraldHoney"
            case .darkTropic: return "Icon-DarkTropic"
            case .sugarTide: return "Icon-SugarTide"
            case .peonyCream: return "Icon-PeonyCream"
            case .pure: return "Icon-Pure"
            case .obsidian: return "Icon-Obsidian"
            }
        }

        /// A small copy of that icon, to show in Settings (app icons can't be shown directly).
        var iconPreview: String {
            switch self {
            case .midnightBrass: return "IconPreview-MidnightBrass"
            case .autumnEmber: return "IconPreview-AutumnEmber"
            case .roseGarden: return "IconPreview-RoseGarden"
            case .velvetDusk: return "IconPreview-VelvetDusk"
            case .emeraldHoney: return "IconPreview-EmeraldHoney"
            case .darkTropic: return "IconPreview-DarkTropic"
            case .sugarTide: return "IconPreview-SugarTide"
            case .peonyCream: return "IconPreview-PeonyCream"
            case .pure: return "IconPreview-Pure"
            case .obsidian: return "IconPreview-Obsidian"
            }
        }

        /// Generated from the theme board (light, light high contrast, dark, dark high
        /// contrast), with shades nudged only where text needed it: AA (4.5:1) in Regular,
        /// AAA (7:1) in High contrast. See ThemeTests.
        var spec: Spec {
            switch self {
            case .midnightBrass:
                return Spec(
                    label: "Midnight & Brass", detail: "Sophisticated, moody, metallic",
                    swatches: [0x192730, 0x617980, 0x6B5851, 0x75473A, 0xDCB8A0],
                    light: .init(background: 0xF8ECE8, surface: 0xFFFFFF, surfaceSecondary: 0xF7E8E8, text: 0x443028,
                          secondaryText: 0x786760, primary: 0x8B6251, onPrimary: 0xFFFFFF, primarySoft: 0xF0D6D6,
                          complementary: 0xAAB6BA, complementarySoft: 0xDDE2E3, onComplementary: 0x3A494D,
                          border: 0xE2D5D1, strongBorder: 0x968680, secondaryAction: 0x826458),
                    lightHigh: .init(background: 0xFCF0E9, surface: 0xFFFFFF, surfaceSecondary: 0xFEF0E4, text: 0x231711,
                          secondaryText: 0x4E423C, primary: 0x6D4935, onPrimary: 0xFFFFFF, primarySoft: 0xFACEA5,
                          complementary: 0xAAB6BA, complementarySoft: 0xDDE2E3, onComplementary: 0x222A2D,
                          border: 0xA59993, strongBorder: 0x7A6E67, secondaryAction: 0x5E4638),
                    dark: .init(background: 0x1E212B, surface: 0x2E313A, surfaceSecondary: 0x3E4049, text: 0xFAF2EF,
                          secondaryText: 0xB8B3B4, primary: 0xC28D75, onPrimary: 0x1E212B, primarySoft: 0x57433F,
                          complementary: 0x2F3841, complementarySoft: 0x272D37, onComplementary: 0xA8B5B9,
                          border: 0x42454D, strongBorder: 0x7C7E84, secondaryAction: 0x7E5C4C),
                    darkHigh: .init(background: 0x12141D, surface: 0x23242D, surfaceSecondary: 0x33353D, text: 0xFFFFFF,
                          secondaryText: 0xDEDEDF, primary: 0xD2A687, onPrimary: 0x12141D, primarySoft: 0x70523F,
                          complementary: 0x272E37, complementarySoft: 0x1D222B, onComplementary: 0xD0D7D9,
                          border: 0x595A61, strongBorder: 0x949599, secondaryAction: 0x805B40))
            case .autumnEmber:
                return Spec(
                    label: "Autumn Ember", detail: "Cozy autumn leaves, cinnamon & plum",
                    swatches: [0xF2DFD4, 0xDFA680, 0xC46545, 0x86516A, 0x561B27],
                    light: .init(background: 0xFCEEEB, surface: 0xFFFFFF, surfaceSecondary: 0xFAEAE9, text: 0x492F2E,
                          secondaryText: 0x7D6765, primary: 0x95605F, onPrimary: 0xFFFFFF, primarySoft: 0xF6D8D7,
                          complementary: 0xE0AA85, complementarySoft: 0xF3DDCE, onComplementary: 0x584233,
                          border: 0xE7D7D4, strongBorder: 0x9A8684, secondaryAction: 0x896462),
                    lightHigh: .init(background: 0xFDEFEA, surface: 0xFFFFFF, surfaceSecondary: 0xFEEEE9, text: 0x26100D,
                          secondaryText: 0x513D39, primary: 0x853A2E, onPrimary: 0xFFFFFF, primarySoft: 0xFBC7B7,
                          complementary: 0xE0AA85, complementarySoft: 0xF3DDCE, onComplementary: 0x34271E,
                          border: 0xA79692, strongBorder: 0x7C6965, secondaryAction: 0x6B3C34),
                    dark: .init(background: 0x341E27, surface: 0x422E36, surfaceSecondary: 0x503E45, text: 0xFDF3F1,
                          secondaryText: 0xC1B3B4, primary: 0xE18074, onPrimary: 0x341E27, primarySoft: 0x704048,
                          complementary: 0x60413E, complementarySoft: 0x4C3133, onComplementary: 0xEDCEB9,
                          border: 0x54424A, strongBorder: 0x897C82, secondaryAction: 0x904940),
                    darkHigh: .init(background: 0x321018, surface: 0x402128, surfaceSecondary: 0x4F3138, text: 0xFFFFFF,
                          secondaryText: 0xE2DEDF, primary: 0xE9A880, onPrimary: 0x321018, primarySoft: 0x86482E,
                          complementary: 0x5F3733, complementarySoft: 0x4A2527, onComplementary: 0xF5E4D9,
                          border: 0x70585D, strongBorder: 0xA39397, secondaryAction: 0x925631))
            case .roseGarden:
                return Spec(
                    label: "Rose Garden", detail: "Romantic roses and earthy olive",
                    swatches: [0xF6E8E1, 0xEDC0C3, 0xC4647E, 0x787F64, 0x4C1C2A],
                    light: .init(background: 0xFDF5F4, surface: 0xFFFFFF, surfaceSecondary: 0xFAEBEB, text: 0x4D2F35,
                          secondaryText: 0x7F666B, primary: 0x9D5F6B, onPrimary: 0xFFFFFF, primarySoft: 0xF6DADB,
                          complementary: 0xB2B7A7, complementarySoft: 0xE0E2DC, onComplementary: 0x45493A,
                          border: 0xE8DDDD, strongBorder: 0x9E8A8D, secondaryAction: 0x8E626B),
                    lightHigh: .init(background: 0xFDEFEF, surface: 0xFFFFFF, surfaceSecondary: 0xFDEEEE, text: 0x240E11,
                          secondaryText: 0x4F3B3D, primary: 0x8A3541, onPrimary: 0xFFFFFF, primarySoft: 0xF7C5C8,
                          complementary: 0xB2B7A7, complementarySoft: 0xE0E2DC, onComplementary: 0x282B22,
                          border: 0xA69596, strongBorder: 0x7B686A, secondaryAction: 0x6C383F),
                    dark: .init(background: 0x2A2A25, surface: 0x393934, surfaceSecondary: 0x484844, text: 0xFEF8F7,
                          secondaryText: 0xBEBAB8, primary: 0xC99B77, onPrimary: 0x2A2A25, primarySoft: 0x6B5145,
                          complementary: 0x3E4035, complementarySoft: 0x35362E, onComplementary: 0xB5B9AA,
                          border: 0x4C4C48, strongBorder: 0x838381, secondaryAction: 0x83654D),
                    darkHigh: .init(background: 0x222218, surface: 0x313128, surfaceSecondary: 0x414138, text: 0xFFFFFF,
                          secondaryText: 0xE0E0DF, primary: 0xDFB2BA, onPrimary: 0x222218, primarySoft: 0x734F52,
                          complementary: 0x383A2C, complementarySoft: 0x2E2F23, onComplementary: 0xD6D9D0,
                          border: 0x64645D, strongBorder: 0x9C9C97, secondaryAction: 0x84535C))
            case .velvetDusk:
                return Spec(
                    label: "Velvet Dusk", detail: "Dreamy, vintage, colorful",
                    swatches: [0xECE3F2, 0xA39ED4, 0x986082, 0xD5AA82, 0x2D295E],
                    light: .init(background: 0xF6EDF7, surface: 0xFFFFFF, surfaceSecondary: 0xF7EBF3, text: 0x403346,
                          secondaryText: 0x746878, primary: 0x7E6488, onPrimary: 0xFFFFFF, primarySoft: 0xF0DBEA,
                          complementary: 0xD7AD87, complementarySoft: 0xEFDECF, onComplementary: 0x544333,
                          border: 0xE0D7E2, strongBorder: 0x928695, secondaryAction: 0x796680),
                    lightHigh: .init(background: 0xF7F0F7, surface: 0xFFFFFF, surfaceSecondary: 0xFDF0F4, text: 0x2A151D,
                          secondaryText: 0x534149, primary: 0x7B3E54, onPrimary: 0xFFFFFF, primarySoft: 0xF7CDDA,
                          complementary: 0xD7AD87, complementarySoft: 0xEFDECF, onComplementary: 0x32281E,
                          border: 0xA598A0, strongBorder: 0x7C6D74, secondaryAction: 0x67404E),
                    dark: .init(background: 0x27233C, surface: 0x36324A, surfaceSecondary: 0x454257, text: 0xF9F2F9,
                          secondaryText: 0xBAB4C0, primary: 0xE2BFDC, onPrimary: 0x27233C, primarySoft: 0x6D4C69,
                          complementary: 0x54464E, complementarySoft: 0x3F3646, onComplementary: 0xE8D0BA,
                          border: 0x4A465B, strongBorder: 0x827F8E, secondaryAction: 0x847081),
                    darkHigh: .init(background: 0x141834, surface: 0x242842, surfaceSecondary: 0x353850, text: 0xFFFFFF,
                          secondaryText: 0xDEDFE3, primary: 0xEDC6B0, onPrimary: 0x141834, primarySoft: 0x61545B,
                          complementary: 0x463E48, complementarySoft: 0x2F2C3F, onComplementary: 0xF2E6DA,
                          border: 0x5A5D71, strongBorder: 0x9597A4, secondaryAction: 0x887264))
            case .emeraldHoney:
                return Spec(
                    label: "Emerald & Honey", detail: "Botanical greens and golden warmth",
                    swatches: [0xF8EEE5, 0xB3BD9F, 0x686C4D, 0xE2A777, 0x1A332C],
                    light: .init(background: 0xF8EBE0, surface: 0xFFFFFF, surfaceSecondary: 0xFAF0E9, text: 0x3B3C2C,
                          secondaryText: 0x6F6C5D, primary: 0x6C6D50, onPrimary: 0xFFFFFF, primarySoft: 0xF6E3D7,
                          complementary: 0xE2A777, complementarySoft: 0xF3DCC9, onComplementary: 0x58412E,
                          border: 0xE1D6CA, strongBorder: 0x8E887A, secondaryAction: 0x6E6C56),
                    lightHigh: .init(background: 0xF2F2EC, surface: 0xFFFFFF, surfaceSecondary: 0xFDF4EA, text: 0x232116,
                          secondaryText: 0x4C4B41, primary: 0x575237, onPrimary: 0xFFFFFF, primarySoft: 0xF7DAB8,
                          complementary: 0xE2A777, complementarySoft: 0xF3DCC9, onComplementary: 0x32251A,
                          border: 0x9F9E96, strongBorder: 0x76756C, secondaryAction: 0x524E3C),
                    dark: .init(background: 0x1A2A28, surface: 0x2A3937, surfaceSecondary: 0x3A4846, text: 0xFAF1E9,
                          secondaryText: 0xB7B5AF, primary: 0xB7CFB6, onPrimary: 0x1A2A28, primarySoft: 0x60664B,
                          complementary: 0x4E4A3D, complementarySoft: 0x363C33, onComplementary: 0xEFCFB4,
                          border: 0x3F4C4A, strongBorder: 0x7A8382, secondaryAction: 0x6B7A6A),
                    darkHigh: .init(background: 0x0E1C1B, surface: 0x1F2C2B, surfaceSecondary: 0x303C3B, text: 0xFFFFFF,
                          secondaryText: 0xDDDFDF, primary: 0xF2CD93, onPrimary: 0x0E1C1B, primarySoft: 0x5C5846,
                          complementary: 0x454033, complementarySoft: 0x2C2F28, onComplementary: 0xF6E5D6,
                          border: 0x56605F, strongBorder: 0x939998, secondaryAction: 0x877253))
            case .darkTropic:
                return Spec(
                    label: "Dark Tropic", detail: "Deep tropical greens, berries and amber",
                    swatches: [0xF6EAE3, 0xA9B390, 0xCF7A8B, 0xD08A4F, 0x481924],
                    light: .init(background: 0xF9EAE7, surface: 0xFFFFFF, surfaceSecondary: 0xFCEAE7, text: 0x4B3031,
                          secondaryText: 0x7D6665, primary: 0x905D5F, onPrimary: 0xFFFFFF, primarySoft: 0xFAD9D4,
                          complementary: 0xAFB998, complementarySoft: 0xDFE3D6, onComplementary: 0x45493A,
                          border: 0xE4D4D1, strongBorder: 0x998383, secondaryAction: 0x866262),
                    lightHigh: .init(background: 0xFCEFEF, surface: 0xFFFFFF, surfaceSecondary: 0xFBEBEE, text: 0x16080A,
                          secondaryText: 0x443638, primary: 0x8F3040, onPrimary: 0xFFFFFF, primarySoft: 0xF3BDC5,
                          complementary: 0xAFB998, complementarySoft: 0xDFE3D6, onComplementary: 0x282B22,
                          border: 0xA09393, strongBorder: 0x726466, secondaryAction: 0x6A333C),
                    dark: .init(background: 0x262726, surface: 0x353635, surfaceSecondary: 0x444544, text: 0xFBF0EE,
                          secondaryText: 0xBBB4B2, primary: 0xC49199, onPrimary: 0x262726, primarySoft: 0x6E343D,
                          complementary: 0x484B42, complementarySoft: 0x383B35, onComplementary: 0xD0D5C2,
                          border: 0x494A49, strongBorder: 0x818281, secondaryAction: 0x673139),
                    darkHigh: .init(background: 0x32111D, surface: 0x40222D, surfaceSecondary: 0x4F323D, text: 0xFFFFFF,
                          secondaryText: 0xE2DEDF, primary: 0xE5A5B8, onPrimary: 0x32111D, primarySoft: 0x854559,
                          complementary: 0x513B3B, complementarySoft: 0x43282D, onComplementary: 0xE5E8DE,
                          border: 0x705861, strongBorder: 0xA39499, secondaryAction: 0x894257))
            case .sugarTide:
                return Spec(
                    label: "Sugar Tide", detail: "Dreamy turquoise and strawberry pink",
                    swatches: [0xEDEDEA, 0xA2D6D2, 0x6FA2A4, 0xF0AFB1, 0xDC5D83],
                    light: .init(background: 0xF5F4F2, surface: 0xFFFFFF, surfaceSecondary: 0xFCEBEB, text: 0x233B3D,
                          secondaryText: 0x5F7071, primary: 0x47777A, onPrimary: 0xFFFFFF, primarySoft: 0xF9DADB,
                          complementary: 0xF0AFB1, complementarySoft: 0xF9DFE0, onComplementary: 0x624748,
                          border: 0xDCDEDC, strongBorder: 0x839090, secondaryAction: 0x537476),
                    lightHigh: .init(background: 0xE9F5F2, surface: 0xFFFFFF, surfaceSecondary: 0xFDEDEF, text: 0x200F14,
                          secondaryText: 0x483D40, primary: 0x7F3D4D, onPrimary: 0xFFFFFF, primarySoft: 0xF8C4CA,
                          complementary: 0xF0AFB1, complementarySoft: 0xF9DFE0, onComplementary: 0x3E2D2E,
                          border: 0x999999, strongBorder: 0x706B6D, secondaryAction: 0x643D46),
                    dark: .init(background: 0x113034, surface: 0x223E42, surfaceSecondary: 0x324D50, text: 0xF8F7F6,
                          secondaryText: 0xB3BBBC, primary: 0x60BABB, onPrimary: 0x113034, primarySoft: 0x815C6A,
                          complementary: 0x375B5D, complementarySoft: 0x25474A, onComplementary: 0xCCE8E6,
                          border: 0x375154, strongBorder: 0x758789, secondaryAction: 0x3E797A),
                    darkHigh: .init(background: 0x04262B, surface: 0x16353A, surfaceSecondary: 0x274449, text: 0xFFFFFF,
                          secondaryText: 0xDCE1E1, primary: 0xF0ABC0, onPrimary: 0x04262B, primarySoft: 0x7D485E,
                          complementary: 0x2D5456, complementarySoft: 0x1A3F42, onComplementary: 0xE3F3F2,
                          border: 0x4F676B, strongBorder: 0x8E9DA0, secondaryAction: 0x94405A))
            case .peonyCream:
                return Spec(
                    label: "Peony Cream", detail: "Soft, feminine, floral and elegant",
                    swatches: [0xF9ECE2, 0xF4CDCC, 0xB26D6C, 0xA6AE90, 0x9EACC8],
                    light: .init(background: 0xFCF2EF, surface: 0xFFFFFF, surfaceSecondary: 0xFBEAEA, text: 0x4A3031,
                          secondaryText: 0x7C6766, primary: 0x966163, onPrimary: 0xFFFFFF, primarySoft: 0xF7D9D8,
                          complementary: 0xB0B79C, complementarySoft: 0xDFE2D7, onComplementary: 0x45483B,
                          border: 0xE7DBD8, strongBorder: 0x9B8988, secondaryAction: 0x896464),
                    lightHigh: .init(background: 0xFCEFEF, surface: 0xFFFFFF, surfaceSecondary: 0xF4F2E6, text: 0x260F14,
                          secondaryText: 0x513C40, primary: 0x883645, onPrimary: 0xFFFFFF, primarySoft: 0xD9D4AA,
                          complementary: 0xB0B79C, complementarySoft: 0xDFE2D7, onComplementary: 0x272922,
                          border: 0xA69597, strongBorder: 0x7C696C, secondaryAction: 0x6C3942),
                    dark: .init(background: 0x242127, surface: 0x333136, surfaceSecondary: 0x434045, text: 0xFDF6F4,
                          secondaryText: 0xBCB6B6, primary: 0xE08B9A, onPrimary: 0x242127, primarySoft: 0x6F6752,
                          complementary: 0x464642, complementarySoft: 0x363536, onComplementary: 0xCED2C2,
                          border: 0x47454A, strongBorder: 0x807E82, secondaryAction: 0x925A64),
                    darkHigh: .init(background: 0x311723, surface: 0x3F2732, surfaceSecondary: 0x4E3742, text: 0xFFFFFF,
                          secondaryText: 0xE2DFE0, primary: 0xEAA9B5, onPrimary: 0x311723, primarySoft: 0x734E59,
                          complementary: 0x4F3E3F, complementarySoft: 0x412C32, onComplementary: 0xE4E7DE,
                          border: 0x6F5D65, strongBorder: 0xA2979C, secondaryAction: 0x976B72))
            case .pure:
                return Spec(
                    label: "Pure", detail: "Clean, minimal, neutral",
                    swatches: [0xFEFEFE, 0xE0E0E1, 0x8A8A8A, 0x8B8B8B, 0x252426],
                    light: .init(background: 0xF8F8F8, surface: 0xFFFFFF, surfaceSecondary: 0xF4F4F4, text: 0x3D3D3D,
                          secondaryText: 0x707070, primary: 0x737273, onPrimary: 0xFFFFFF, primarySoft: 0xEBEBEB,
                          complementary: 0xE0E0E1, complementarySoft: 0xF3F3F3, onComplementary: 0x636364,
                          border: 0xE2E2E2, strongBorder: 0x909090, secondaryAction: 0x727172),
                    lightHigh: .init(background: 0xF7F7F7, surface: 0xFFFFFF, surfaceSecondary: 0xF7F7F7, text: 0x262626,
                          secondaryText: 0x505050, primary: 0x545455, onPrimary: 0xFFFFFF, primarySoft: 0xE5E5E5,
                          complementary: 0xE0E0E1, complementarySoft: 0xF3F3F3, onComplementary: 0x474748,
                          border: 0xA3A3A3, strongBorder: 0x7A7A7A, secondaryAction: 0x525252),
                    dark: .init(background: 0x2E2E31, surface: 0x3D3D3F, surfaceSecondary: 0x4B4B4E, text: 0xFAFAFA,
                          secondaryText: 0xBDBDBE, primary: 0xDDDDDD, onPrimary: 0x2E2E31, primarySoft: 0x686868,
                          complementary: 0x5C5C5F, complementarySoft: 0x47474A, onComplementary: 0xEEEEEE,
                          border: 0x4F4F52, strongBorder: 0x868688, secondaryAction: 0x767676),
                    darkHigh: .init(background: 0x0E0E0D, surface: 0x1F1F1E, surfaceSecondary: 0x30302F, text: 0xFFFFFF,
                          secondaryText: 0xDDDDDD, primary: 0xE6E6E6, onPrimary: 0x0E0E0D, primarySoft: 0x575757,
                          complementary: 0x454544, complementarySoft: 0x2B2B2B, onComplementary: 0xF6F6F6,
                          border: 0x565656, strongBorder: 0x939392, secondaryAction: 0x767676))
            case .obsidian:
                return Spec(
                    label: "Obsidian", detail: "True black, monochromatic",
                    swatches: [0x060606, 0x4D4C4D, 0x505050, 0x9F9F9F, 0xCECDCD],
                    light: .init(background: 0xF7F6F6, surface: 0xFFFFFF, surfaceSecondary: 0xF2F1F2, text: 0x3A3A3A,
                          secondaryText: 0x6F6E6E, primary: 0x707070, onPrimary: 0xFFFFFF, primarySoft: 0xE7E6E7,
                          complementary: 0xB4B4B4, complementarySoft: 0xE1E1E1, onComplementary: 0x464646,
                          border: 0xE0DFDF, strongBorder: 0x8F8E8E, secondaryAction: 0x706F6F),
                    lightHigh: .init(background: 0xF2F2F2, surface: 0xFFFFFF, surfaceSecondary: 0xF1F1F1, text: 0x131314,
                          secondaryText: 0x404040, primary: 0x4A4B4E, onPrimary: 0xFFFFFF, primarySoft: 0xCFD0CF,
                          complementary: 0xB4B4B4, complementarySoft: 0xE1E1E1, onComplementary: 0x292929,
                          border: 0x999999, strongBorder: 0x6C6C6D, secondaryAction: 0x454647),
                    dark: .init(background: 0x212327, surface: 0x313236, surfaceSecondary: 0x404245, text: 0xF9F9F9,
                          secondaryText: 0xB8B9BA, primary: 0xC4C4C5, onPrimary: 0x212327, primarySoft: 0x545555,
                          complementary: 0x424346, complementarySoft: 0x333438, onComplementary: 0xCACACA,
                          border: 0x45464A, strongBorder: 0x7E7F82, secondaryAction: 0x767677),
                    darkHigh: .init(background: 0x0C0C0C, surface: 0x1D1D1D, surfaceSecondary: 0x2E2E2E, text: 0xFFFFFF,
                          secondaryText: 0xDDDDDD, primary: 0xD9DAD9, onPrimary: 0x0C0C0C, primarySoft: 0x585757,
                          complementary: 0x323232, complementarySoft: 0x212121, onComplementary: 0xE2E2E2,
                          border: 0x555555, strongBorder: 0x929292, secondaryAction: 0x757675))
            }
        }
    }

    /// One look of a theme, every color worked out.
    struct Look: Equatable {
        let background, surface, surfaceSecondary, text, secondaryText, primary, onPrimary: UInt32
        let primarySoft, complementary, complementarySoft, onComplementary: UInt32
        let border, strongBorder, secondaryAction: UInt32
    }

    /// A theme: its name, its five swatches and its four looks.
    struct Spec: Equatable {
        let label: String
        /// "Romantic roses and earthy olive"
        let detail: String
        /// The five swatches shown in Settings.
        let swatches: [UInt32]
        let light, lightHigh, dark, darkHigh: Look

        var signature: [UInt32] { swatches }
    }

    /// Status colors. Muted to sit with every theme; stronger in High contrast;
    /// lighter in dark mode so they read on dark backgrounds.
    struct Status: Equatable {
        let success, warning, error, urgent, tentative, disabled, now: UInt32
        /// Swipe action fills (white labels on them).
        let doneAction, dropAction: UInt32

        static let regular = Status(success: 0x3D7354, warning: 0x8A5A12, error: 0xA8323E,
                                    urgent: 0x9A4A2E, tentative: 0x66647C, disabled: 0x9B9B9B, now: 0xC23B3B,
                                    doneAction: 0x3D7354, dropAction: 0xA8323E)
        static let high = Status(success: 0x23503A, warning: 0x664000, error: 0x841C28,
                                 urgent: 0x76341C, tentative: 0x4A485E, disabled: 0x737373, now: 0x9E1F1F,
                                 doneAction: 0x23503A, dropAction: 0x841C28)
        static let regularDark = Status(success: 0x86C29F, warning: 0xE2B866, error: 0xF09097,
                                        urgent: 0xE7A184, tentative: 0xB4B2CA, disabled: 0x6E6E6E, now: 0xFF8A8A,
                                        doneAction: 0x3D7354, dropAction: 0xA8323E)
        static let highDark = Status(success: 0xABDEC0, warning: 0xF2D08F, error: 0xFFB5B8,
                                     urgent: 0xF6C2A8, tentative: 0xD3D1E5, disabled: 0x8A8A8A, now: 0xFFB8B8,
                                     doneAction: 0x23503A, dropAction: 0x841C28)
    }

    /// Every token, worked out from a theme at a contrast.
    struct Tokens: Equatable {
        let background, surface, surfaceSecondary, primary, onPrimary, primarySoft, onPrimarySoft: UInt32
        let complementary, complementarySoft, onComplementary: UInt32
        let text, secondaryText, border, strongBorder, icon: UInt32
        let activeNavigation, inactiveNavigation, secondaryAction: UInt32
        let status: Status

        static func make(_ name: Name, _ contrast: Contrast, dark: Bool = false) -> Tokens {
            let s = name.spec
            let high = contrast == .high
            let l = dark ? (high ? s.darkHigh : s.dark) : (high ? s.lightHigh : s.light)
            return Tokens(
                background: l.background, surface: l.surface, surfaceSecondary: l.surfaceSecondary,
                primary: l.primary, onPrimary: l.onPrimary, primarySoft: l.primarySoft, onPrimarySoft: l.text,
                complementary: l.complementary, complementarySoft: l.complementarySoft,
                onComplementary: l.onComplementary,
                text: l.text, secondaryText: l.secondaryText, border: l.border, strongBorder: l.strongBorder,
                icon: high ? l.text : l.secondaryText,
                activeNavigation: l.primary, inactiveNavigation: l.secondaryText,
                secondaryAction: l.secondaryAction,
                status: dark ? (high ? .highDark : .regularDark) : (high ? .high : .regular))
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

/// The theme, contrast and mode I picked, remembered on this phone (UserDefaults,
/// like the rest of wait.'s preferences). New: Rose Garden, Regular, Auto.
@Observable
final class ThemeSettings {
    static let shared = ThemeSettings()

    /// Keys kept from the first version of themes, so earlier picks carry over.
    private static let nameKey = "themeName"
    private static let contrastKey = "themeMoreContrast"
    private static let modeKey = "themeAppearance"
    private let defaults: UserDefaults

    var choice: Theme.Name {
        didSet {
            defaults.set(choice.rawValue, forKey: Self.nameKey)
            rebuild()
        }
    }
    var contrast: Theme.Contrast {
        didSet {
            defaults.set(contrast == .high, forKey: Self.contrastKey)
            rebuild()
        }
    }
    var mode: Theme.Mode {
        didSet { defaults.set(mode.rawValue, forKey: Self.modeKey) }
    }
    private(set) var light: Theme.Tokens
    private(set) var dark: Theme.Tokens

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let choice = defaults.string(forKey: Self.nameKey).flatMap(Theme.Name.init) ?? .roseGarden
        let contrast: Theme.Contrast = defaults.bool(forKey: Self.contrastKey) ? .high : .regular
        self.choice = choice
        self.contrast = contrast
        mode = defaults.string(forKey: Self.modeKey).flatMap(Theme.Mode.init) ?? .phone
        light = .make(choice, contrast)
        dark = .make(choice, contrast, dark: true)
    }

    private func rebuild() {
        light = .make(choice, contrast)
        dark = .make(choice, contrast, dark: true)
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

    /// Light / Dark / Auto, set on the windows themselves. SwiftUI's preferredColorScheme
    /// doesn't reliably switch back (Light → Dark, or to Auto) and skips open sheets like
    /// Settings, so parts of the screen kept the old look. The window's style reaches
    /// every screen and sheet at once.
    static func applyMode(_ mode: Theme.Mode) {
        let style: UIUserInterfaceStyle = switch mode {
        case .light: .light
        case .dark: .dark
        case .phone: .unspecified
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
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

/// The home screen icon, in any theme's colors, picked on its own in Settings (not with
/// the theme: iOS always says "You have changed the icon for wait." and nothing can skip
/// that, so browsing themes would pop it up every tap).
enum AppIcon {
    @MainActor
    static var current: Theme.Name {
        let name = UIApplication.shared.alternateIconName
        return Theme.Name.allCases.first { $0.iconName == name } ?? .roseGarden
    }

    @MainActor
    static func set(_ theme: Theme.Name) async {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != theme.iconName else { return }
        do {
            try await app.setAlternateIconName(theme.iconName)
        } catch {
            print("wait.: couldn't change the app icon: \(error)")
        }
    }
}
