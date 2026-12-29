import SwiftUI
import UIKit

/// Design tokens. Views use these semantic names, never raw hex values, so every
/// theme shares the same views. See docs/PRD.md §6 and "Appearance" in ios/README.md.
///
/// The colors come from the theme, contrast and mode picked in Settings → Appearance
/// (21 themes × Regular / High × Light / Dark). Each theme has its own four looks, from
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
        // 43: the bold ones.
        case merlotNoir = "merlot"
        case blackDiamond = "diamond"
        case wasabiClay = "wasabi"
        case nightSea = "nightsea"
        case lotusLagoon = "lotus"
        case violetHour = "violet"
        case fireflyNight = "firefly"
        case peachFizz = "peach"
        case berryLimeade = "limeade"
        case razzleberry = "razz"
        case cosmicCandy = "candy"

        var id: String { rawValue }
        var label: String { spec.label }

        /// 43: the bright, eccentric ones, in their own group in Settings.
        var isBold: Bool { Self.bold.contains(self) }
        static let bold: [Name] = [.merlotNoir, .blackDiamond, .wasabiClay, .nightSea, .lotusLagoon, .violetHour, .fireflyNight, .peachFizz, .berryLimeade, .razzleberry, .cosmicCandy]
        static let soft: [Name] = allCases.filter { !$0.isBold }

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
            case .merlotNoir: return "Icon-MerlotNoir"
            case .blackDiamond: return "Icon-BlackDiamond"
            case .wasabiClay: return "Icon-WasabiClay"
            case .nightSea: return "Icon-NightSea"
            case .lotusLagoon: return "Icon-LotusLagoon"
            case .violetHour: return "Icon-VioletHour"
            case .fireflyNight: return "Icon-FireflyNight"
            case .peachFizz: return "Icon-PeachFizz"
            case .berryLimeade: return "Icon-BerryLimeade"
            case .razzleberry: return "Icon-Razzleberry"
            case .cosmicCandy: return "Icon-CosmicCandy"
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
            case .merlotNoir: return "IconPreview-MerlotNoir"
            case .blackDiamond: return "IconPreview-BlackDiamond"
            case .wasabiClay: return "IconPreview-WasabiClay"
            case .nightSea: return "IconPreview-NightSea"
            case .lotusLagoon: return "IconPreview-LotusLagoon"
            case .violetHour: return "IconPreview-VioletHour"
            case .fireflyNight: return "IconPreview-FireflyNight"
            case .peachFizz: return "IconPreview-PeachFizz"
            case .berryLimeade: return "IconPreview-BerryLimeade"
            case .razzleberry: return "IconPreview-Razzleberry"
            case .cosmicCandy: return "IconPreview-CosmicCandy"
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
            case .merlotNoir:
                return Spec(
                    label: "Merlot Noir", detail: "Old money: wine, olive and tobacco",
                    swatches: [0xE6E0D6, 0x4B1E23, 0x6B6F4E, 0x1C2430, 0x8A5A2B, 0x121212],
                    light: .init(background: 0xF4F1ED, surface: 0xFFFFFF, surfaceSecondary: 0xEDE8E9, text: 0x291013,
                          secondaryText: 0x756565, primary: 0x4B1E23, onPrimary: 0xFFFFFF, primarySoft: 0xDFD6D7,
                          complementary: 0xB1B3B7, complementarySoft: 0xE0E1E2, onComplementary: 0x11161D,
                          border: 0xDCD6D3, strongBorder: 0x968887, secondaryAction: 0x604244),
                    lightHigh: .init(background: 0xF7F5F2, surface: 0xFFFFFF, surfaceSecondary: 0xF8F6F7, text: 0x1D0B0E,
                          secondaryText: 0x493A3C, primary: 0x40191E, onPrimary: 0xFFFFFF, primarySoft: 0xE9E2E3,
                          complementary: 0xB1B3B7, complementarySoft: 0xE0E1E2, onComplementary: 0x11161D,
                          border: 0xA09797, strongBorder: 0x746969, secondaryAction: 0x442A2D),
                    dark: .init(background: 0x121212, surface: 0x232323, surfaceSecondary: 0x333333, text: 0xF7F5F2,
                          secondaryText: 0xB2B1AF, primary: 0xC9A27A, onPrimary: 0x121212, primarySoft: 0x40362C,
                          complementary: 0x15171A, complementarySoft: 0x131516, onComplementary: 0x868B90,
                          border: 0x383838, strongBorder: 0x767676, secondaryAction: 0x83694F),
                    darkHigh: .init(background: 0x0C0C0C, surface: 0x1D1D1D, surfaceSecondary: 0x2E2E2E, text: 0xFFFFFF,
                          secondaryText: 0xDDDDDD, primary: 0xD1B08E, onPrimary: 0x0C0C0C, primarySoft: 0x40362C,
                          complementary: 0x101215, complementarySoft: 0x0E0F11, onComplementary: 0xBBBDC1,
                          border: 0x555555, strongBorder: 0x929292, secondaryAction: 0x88725C))
            case .blackDiamond:
                return Spec(
                    label: "Black Diamond", detail: "Ballroom black, steel blue and gold",
                    swatches: [0x171719, 0x364958, 0x89A6B8, 0xE8FDFF, 0xE7CB9C, 0x745C4E],
                    light: .init(background: 0xF5FEFF, surface: 0xFFFFFF, surfaceSecondary: 0xEBEDEE, text: 0x1E2830,
                          secondaryText: 0x636C72, primary: 0x364958, onPrimary: 0xFFFFFF, primarySoft: 0xDBDEE1,
                          complementary: 0xE7CB9C, complementarySoft: 0xF5EAD7, onComplementary: 0x635743,
                          border: 0xDBE4E6, strongBorder: 0x8B9498, secondaryAction: 0x4C5A65),
                    lightHigh: .init(background: 0xF8FEFF, surface: 0xFFFFFF, surfaceSecondary: 0xF8F8F9, text: 0x151C22,
                          secondaryText: 0x42494E, primary: 0x2E3E4B, onPrimary: 0xFFFFFF, primarySoft: 0xE6E8EA,
                          complementary: 0xE7CB9C, complementarySoft: 0xF5EAD7, onComplementary: 0x433B2D,
                          border: 0x9DA4A7, strongBorder: 0x70767A, secondaryAction: 0x38444C),
                    dark: .init(background: 0x171719, surface: 0x272729, surfaceSecondary: 0x373739, text: 0xF8FEFF,
                          secondaryText: 0xB4B9BA, primary: 0xE7CB9C, onPrimary: 0x171719, primarySoft: 0x4B443A,
                          complementary: 0x4D463B, complementarySoft: 0x34302B, onComplementary: 0xF2E2C9,
                          border: 0x3C3C3E, strongBorder: 0x78787A, secondaryAction: 0x847459),
                    darkHigh: .init(background: 0x0F0F10, surface: 0x202021, surfaceSecondary: 0x313131, text: 0xFFFFFF,
                          secondaryText: 0xDDDDDE, primary: 0xEBD3AB, onPrimary: 0x0F0F10, primarySoft: 0x4B443A,
                          complementary: 0x474034, complementarySoft: 0x2D2924, onComplementary: 0xF8EFE1,
                          border: 0x575758, strongBorder: 0x939393, secondaryAction: 0x82745E))
            case .wasabiClay:
                return Spec(
                    label: "Wasabi & Clay", detail: "Liquid emerald, khaki and burnt clay",
                    swatches: [0x284139, 0x809076, 0xF8D794, 0xB86830, 0x111A19],
                    light: .init(background: 0xFCEDCF, surface: 0xFFFFFF, surfaceSecondary: 0xEAECEB, text: 0x16241F,
                          secondaryText: 0x696C5F, primary: 0x284139, onPrimary: 0xFFFFFF, primarySoft: 0xD8DDDB,
                          complementary: 0xD7AB8A, complementarySoft: 0xEFDDD0, onComplementary: 0x683B1C,
                          border: 0xE0D5BA, strongBorder: 0x8A8A78, secondaryAction: 0x48564C),
                    lightHigh: .init(background: 0xFDF2DD, surface: 0xFFFFFF, surfaceSecondary: 0xF7F8F8, text: 0x0F1916,
                          secondaryText: 0x3F443E, primary: 0x223730, onPrimary: 0xFFFFFF, primarySoft: 0xE4E7E6,
                          complementary: 0xD7AB8A, complementarySoft: 0xEFDDD0, onComplementary: 0x3C2210,
                          border: 0x9E9B8D, strongBorder: 0x6E7066, secondaryAction: 0x303E37),
                    dark: .init(background: 0x111A19, surface: 0x222A29, surfaceSecondary: 0x323A39, text: 0xFDF2DD,
                          secondaryText: 0xB6B1A2, primary: 0xF8D794, onPrimary: 0x111A19, primarySoft: 0x4B4938,
                          complementary: 0x3C2E1F, complementarySoft: 0x28251C, onComplementary: 0xD8AC8D,
                          border: 0x373F3E, strongBorder: 0x757A7A, secondaryAction: 0x867450),
                    darkHigh: .init(background: 0x0B1110, surface: 0x1C2221, surfaceSecondary: 0x2D3231, text: 0xFFFFFF,
                          secondaryText: 0xDDDEDE, primary: 0xF9DDA4, onPrimary: 0x0B1110, primarySoft: 0x4B4938,
                          complementary: 0x382818, complementarySoft: 0x231D14, onComplementary: 0xEAD2C1,
                          border: 0x545858, strongBorder: 0x919493, secondaryAction: 0x837557))
            case .nightSea:
                return Spec(
                    label: "Night Sea", detail: "Last light over dark water",
                    swatches: [0x0C1519, 0x162127, 0x3A3534, 0x724B39, 0xCF9D7B],
                    light: .init(background: 0xF5ECE5, surface: 0xFFFFFF, surfaceSecondary: 0xF1EDEB, text: 0x3F291F,
                          secondaryText: 0x7A685F, primary: 0x724B39, onPrimary: 0xFFFFFF, primarySoft: 0xE6DFDB,
                          complementary: 0xD7AC8F, complementarySoft: 0xEFDED2, onComplementary: 0x574234,
                          border: 0xDFD5CD, strongBorder: 0x96867D, secondaryAction: 0x765A4C),
                    lightHigh: .init(background: 0xF8F1EC, surface: 0xFFFFFF, surfaceSecondary: 0xFAF8F8, text: 0x2C1D16,
                          secondaryText: 0x554741, primary: 0x614030, onPrimary: 0xFFFFFF, primarySoft: 0xEEE9E6,
                          complementary: 0xD7AC8F, complementarySoft: 0xEFDED2, onComplementary: 0x33271E,
                          border: 0xA69C96, strongBorder: 0x7E726C, secondaryAction: 0x5B4438),
                    dark: .init(background: 0x0C1519, surface: 0x1D2529, surfaceSecondary: 0x2E3639, text: 0xF8F2ED,
                          secondaryText: 0xB1B0AD, primary: 0xCF9D7B, onPrimary: 0x0C1519, primarySoft: 0x3D3732,
                          complementary: 0x3F3832, complementarySoft: 0x272827, onComplementary: 0xE5C9B6,
                          border: 0x333A3E, strongBorder: 0x72777A, secondaryAction: 0x876650),
                    darkHigh: .init(background: 0x080E10, surface: 0x191F21, surfaceSecondary: 0x2B3031, text: 0xFFFFFF,
                          secondaryText: 0xDCDDDE, primary: 0xD6AC8F, onPrimary: 0x080E10, primarySoft: 0x3D3732,
                          complementary: 0x3C332C, complementarySoft: 0x24221F, onComplementary: 0xF1E2D7,
                          border: 0x525658, strongBorder: 0x909393, secondaryAction: 0x8B705D))
            case .lotusLagoon:
                return Spec(
                    label: "Lotus Lagoon", detail: "Jungle teal and lotus pink",
                    swatches: [0x015C6B, 0x0998A3, 0xEDAFBA, 0xD14063, 0xA0CD99, 0x268144],
                    light: .init(background: 0xFAE9EC, surface: 0xFFFFFF, surfaceSecondary: 0xE6EFF0, text: 0x01333B,
                          secondaryText: 0x567077, primary: 0x015C6B, onPrimary: 0xFFFFFF, primarySoft: 0xD1E2E4,
                          complementary: 0xE8A3B4, complementarySoft: 0xF6DAE1, onComplementary: 0x7D263B,
                          border: 0xDCD3D7, strongBorder: 0x798B90, secondaryAction: 0x2C6671),
                    lightHigh: .init(background: 0xFBEFF1, surface: 0xFFFFFF, surfaceSecondary: 0xF5F9F9, text: 0x002329,
                          secondaryText: 0x324C51, primary: 0x014E5B, onPrimary: 0xFFFFFF, primarySoft: 0xDFEBEC,
                          complementary: 0xE8A3B4, complementarySoft: 0xF6DAE1, onComplementary: 0x4D1825,
                          border: 0x979DA1, strongBorder: 0x647579, secondaryAction: 0x1A4D56),
                    dark: .init(background: 0x0A272B, surface: 0x1B363A, surfaceSecondary: 0x2C4549, text: 0xFCF0F2,
                          secondaryText: 0xB3B4B6, primary: 0xEDAFBA, onPrimary: 0x0A272B, primarySoft: 0x43494F,
                          complementary: 0x3E2E3A, complementarySoft: 0x262A33, onComplementary: 0xE696A9,
                          border: 0x314A4D, strongBorder: 0x718284, secondaryAction: 0x926C73),
                    darkHigh: .init(background: 0x06191C, surface: 0x17292C, surfaceSecondary: 0x29393C, text: 0xFFFFFF,
                          secondaryText: 0xDCDFDF, primary: 0xF0BBC4, onPrimary: 0x06191C, primarySoft: 0x43494F,
                          complementary: 0x3B232E, complementarySoft: 0x221E26, onComplementary: 0xF1C6D0,
                          border: 0x515E60, strongBorder: 0x8F9899, secondaryAction: 0x8C6E72))
            case .violetHour:
                return Spec(
                    label: "Violet Hour", detail: "Purple mountains at sunset",
                    swatches: [0x3B4029, 0x3A3472, 0x8A70C7, 0xB368A9, 0xE687B1, 0xFDCFEA],
                    light: .init(background: 0xFEE9F6, surface: 0xFFFFFF, surfaceSecondary: 0xECEBF1, text: 0x201D3F,
                          secondaryText: 0x6F6681, primary: 0x3A3472, onPrimary: 0xFFFFFF, primarySoft: 0xDCDAE6,
                          complementary: 0xEB9DC0, complementarySoft: 0xF7D8E6, onComplementary: 0x633A4C,
                          border: 0xE3D1E0, strongBorder: 0x92859C, secondaryAction: 0x544D7A),
                    lightHigh: .init(background: 0xFEF0F9, surface: 0xFFFFFF, surfaceSecondary: 0xF8F7FA, text: 0x16142C,
                          secondaryText: 0x444055, primary: 0x312C61, onPrimary: 0xFFFFFF, primarySoft: 0xE6E5EE,
                          complementary: 0xEB9DC0, complementarySoft: 0xF7D8E6, onComplementary: 0x39212B,
                          border: 0xA198A7, strongBorder: 0x736C7E, secondaryAction: 0x3A365B),
                    dark: .init(background: 0x1E1A3D, surface: 0x2E2A4B, surfaceSecondary: 0x3E3A58, text: 0xFEF0F9,
                          secondaryText: 0xBBB0C1, primary: 0xE687B1, onPrimary: 0x1E1A3D, primarySoft: 0x50355A,
                          complementary: 0x52365B, complementarySoft: 0x3A294D, onComplementary: 0xF1BDD4,
                          border: 0x423F5C, strongBorder: 0x7C7A8E, secondaryAction: 0x965873),
                    darkHigh: .init(background: 0x141128, surface: 0x242237, surfaceSecondary: 0x353246, text: 0xFFFFFF,
                          secondaryText: 0xDEDEE1, primary: 0xEA99BD, onPrimary: 0x141128, primarySoft: 0x50355A,
                          complementary: 0x4B304C, complementarySoft: 0x31223B, onComplementary: 0xF8DBE8,
                          border: 0x5A5868, strongBorder: 0x95949E, secondaryAction: 0x98637B))
            case .fireflyNight:
                return Spec(
                    label: "Firefly Night", detail: "Starry lilac, cobalt and deep lagoon",
                    swatches: [0x9681D9, 0x463181, 0x082674, 0x3365CA, 0x2C7B91, 0x0F4456],
                    light: .init(background: 0xEFECF9, surface: 0xFFFFFF, surfaceSecondary: 0xEBF0FA, text: 0x1B366C,
                          secondaryText: 0x596B96, primary: 0x3365CA, onPrimary: 0xFFFFFF, primarySoft: 0xDAE3F5,
                          complementary: 0xB9ABE4, complementarySoft: 0xE3DDF4, onComplementary: 0x4A3F6B,
                          border: 0xD6D6E8, strongBorder: 0x7A88AB, secondaryAction: 0x4668B0),
                    lightHigh: .init(background: 0xF3F1FB, surface: 0xFFFFFF, surfaceSecondary: 0xF7F9FD, text: 0x122347,
                          secondaryText: 0x3F4C6B, primary: 0x274E9D, onPrimary: 0xFFFFFF, primarySoft: 0xE5EBF8,
                          complementary: 0xB9ABE4, complementarySoft: 0xE3DDF4, onComplementary: 0x2A243D,
                          border: 0x999FB3, strongBorder: 0x6C758F, secondaryAction: 0x334D84),
                    dark: .init(background: 0x0A1A45, surface: 0x1B2A52, surfaceSecondary: 0x2C3A5F, text: 0xF4F2FB,
                          secondaryText: 0xAEB1C4, primary: 0x9A86DB, onPrimary: 0x0A1A45, primarySoft: 0x2D346A,
                          complementary: 0x2E356B, complementarySoft: 0x1E285A, onComplementary: 0xC5BAEA,
                          border: 0x313F63, strongBorder: 0x717A93, secondaryAction: 0x62548D),
                    darkHigh: .init(background: 0x06112D, surface: 0x17223C, surfaceSecondary: 0x29324A, text: 0xFFFFFF,
                          secondaryText: 0xDCDEE2, primary: 0xB3A4E4, onPrimary: 0x06112D, primarySoft: 0x2D346A,
                          complementary: 0x2B2E5A, complementarySoft: 0x1A2145, onComplementary: 0xE0D9F4,
                          border: 0x51586C, strongBorder: 0x8F94A0, secondaryAction: 0x6C6091))
            case .peachFizz:
                return Spec(
                    label: "Peach Fizz", detail: "Juicy peach, ember and orange",
                    swatches: [0xB92708, 0xEE9520, 0xA1A89D, 0xED9F58, 0xD15F12],
                    light: .init(background: 0xFBEBDC, surface: 0xFFFFFF, surfaceSecondary: 0xF8EAE7, text: 0x661504,
                          secondaryText: 0x985C4C, primary: 0xB92708, onPrimary: 0xFFFFFF, primarySoft: 0xF2D8D3,
                          complementary: 0xF2A542, complementarySoft: 0xFADBB3, onComplementary: 0x643E0D,
                          border: 0xE9D1C2, strongBorder: 0xAE7D6D, secondaryAction: 0xA8422A),
                    lightHigh: .init(background: 0xFCF0E4, surface: 0xFFFFFF, surfaceSecondary: 0xFCF7F6, text: 0x470F03,
                          secondaryText: 0x6B3C30, primary: 0x9D2107, onPrimary: 0xFFFFFF, primarySoft: 0xF6E4E0,
                          complementary: 0xF2A542, complementarySoft: 0xFADBB3, onComplementary: 0x3C2508,
                          border: 0xB4968A, strongBorder: 0x8F695D, secondaryAction: 0x842E1C),
                    dark: .init(background: 0x2A1510, surface: 0x392521, surfaceSecondary: 0x483631, text: 0xFCF1E6,
                          secondaryText: 0xBDAFA6, primary: 0xEE9520, onPrimary: 0x2A1510, primarySoft: 0x5B3514,
                          complementary: 0x5D3614, complementarySoft: 0x452712, onComplementary: 0xF6C584,
                          border: 0x4C3A36, strongBorder: 0x837774, secondaryAction: 0x9B6115),
                    darkHigh: .init(background: 0x1B0E0A, surface: 0x2B1F1B, surfaceSecondary: 0x3B302C, text: 0xFFFFFF,
                          secondaryText: 0xDFDDDD, primary: 0xF1A541, onPrimary: 0x1B0E0A, primarySoft: 0x5B3514,
                          complementary: 0x523110, complementarySoft: 0x39210D, onComplementary: 0xFADFBC,
                          border: 0x5F5654, strongBorder: 0x989391, secondaryAction: 0x9D6B2A))
            case .berryLimeade:
                return Spec(
                    label: "Berry Limeade", detail: "Strawberry, lime and ice",
                    swatches: [0xD33243, 0xE07C8E, 0xA9BF53, 0x718804, 0x3B9890, 0xA0D8CD],
                    light: .init(background: 0xDEF1EE, surface: 0xFFFFFF, surfaceSecondary: 0xFBEBEC, text: 0x6A1922,
                          secondaryText: 0x8F5E64, primary: 0xC83040, onPrimary: 0xFFFFFF, primarySoft: 0xF7DADD,
                          complementary: 0xA9BF53, complementarySoft: 0xDDE5BA, onComplementary: 0x424B20,
                          border: 0xD0D7D6, strongBorder: 0xA18083, secondaryAction: 0xAC4752),
                    lightHigh: .init(background: 0xE7F5F3, surface: 0xFFFFFF, surfaceSecondary: 0xFDF7F8, text: 0x451016,
                          secondaryText: 0x653E42, primary: 0x9A2431, onPrimary: 0xFFFFFF, primarySoft: 0xF9E5E7,
                          complementary: 0xA9BF53, complementarySoft: 0xDDE5BA, onComplementary: 0x262C13,
                          border: 0xA6999B, strongBorder: 0x866C6E, secondaryAction: 0x80313A),
                    dark: .init(background: 0x142624, surface: 0x243533, surfaceSecondary: 0x354443, text: 0xE8F5F3,
                          secondaryText: 0xA8B7B5, primary: 0xE07C8E, onPrimary: 0x142624, primarySoft: 0x473C3F,
                          complementary: 0x3B4E30, complementarySoft: 0x293B2B, onComplementary: 0xD0DCA0,
                          border: 0x3A4947, strongBorder: 0x778180, secondaryAction: 0x92515C),
                    darkHigh: .init(background: 0x0D1917, surface: 0x1E2927, surfaceSecondary: 0x2F3937, text: 0xFFFFFF,
                          secondaryText: 0xDDDFDF, primary: 0xE89DAB, onPrimary: 0x0D1917, primarySoft: 0x473C3F,
                          complementary: 0x364427, complementarySoft: 0x23301F, onComplementary: 0xE5ECCB,
                          border: 0x565E5D, strongBorder: 0x929897, secondaryAction: 0x955E67))
            case .razzleberry:
                return Spec(
                    label: "Razzleberry", detail: "Raspberry pink and blueberry",
                    swatches: [0xB35A8A, 0xF6B7C7, 0xB6A5CE, 0x523F77, 0x7880AE, 0xA3BBD7],
                    light: .init(background: 0xFCE9EE, surface: 0xFFFFFF, surfaceSecondary: 0xF7EEF3, text: 0x572C43,
                          secondaryText: 0x866173, primary: 0xA0507B, onPrimary: 0xFFFFFF, primarySoft: 0xF0E1E9,
                          complementary: 0xBFAFD4, complementarySoft: 0xE5DFEE, onComplementary: 0x4B4456,
                          border: 0xE8D2D9, strongBorder: 0xA0808E, secondaryAction: 0x935877),
                    lightHigh: .init(background: 0xFDEEF2, surface: 0xFFFFFF, surfaceSecondary: 0xFCF9FA, text: 0x361B2A,
                          secondaryText: 0x5E4552, primary: 0x793D5D, onPrimary: 0xFFFFFF, primarySoft: 0xF4EAF0,
                          complementary: 0xBFAFD4, complementarySoft: 0xE5DFEE, onComplementary: 0x2C2832,
                          border: 0xAD9AA2, strongBorder: 0x866F7A, secondaryAction: 0x6C4158),
                    dark: .init(background: 0x221A35, surface: 0x312A43, surfaceSecondary: 0x413A51, text: 0xFDF0F3,
                          secondaryText: 0xBBB0BA, primary: 0xF6B7C7, onPrimary: 0x221A35, primarySoft: 0x57415A,
                          complementary: 0x483E5D, complementarySoft: 0x372D4A, onComplementary: 0xD7CEE4,
                          border: 0x453F55, strongBorder: 0x7F7A8A, secondaryAction: 0x926C75),
                    darkHigh: .init(background: 0x161122, surface: 0x262231, surfaceSecondary: 0x373241, text: 0xFFFFFF,
                          secondaryText: 0xDEDEE0, primary: 0xF7C2CF, onPrimary: 0x161122, primarySoft: 0x57415A,
                          complementary: 0x40374F, complementarySoft: 0x2C263A, onComplementary: 0xE9E4F0,
                          border: 0x5C5864, strongBorder: 0x96949C, secondaryAction: 0x8C6E75))
            case .cosmicCandy:
                return Spec(
                    label: "Cosmic Candy", detail: "Raspberry swirl and strawberry milk",
                    swatches: [0x6B1730, 0xB33A5E, 0xF4A7A3, 0xE2768A],
                    light: .init(background: 0xFCE9E8, surface: 0xFFFFFF, surfaceSecondary: 0xF7ECEF, text: 0x622034,
                          secondaryText: 0x915D6A, primary: 0xB33A5E, onPrimary: 0xFFFFFF, primarySoft: 0xF1DCE2,
                          complementary: 0xEB9FAE, complementarySoft: 0xF7D9DF, onComplementary: 0x6A3741,
                          border: 0xEAD1D2, strongBorder: 0xA87C86, secondaryAction: 0xA24C64),
                    lightHigh: .init(background: 0xFDEFEE, surface: 0xFFFFFF, surfaceSecondary: 0xFCF8F9, text: 0x401522,
                          secondaryText: 0x66414B, primary: 0x8F2E4B, onPrimary: 0xFFFFFF, primarySoft: 0xF5E6EB,
                          complementary: 0xEB9FAE, complementarySoft: 0xF7D9DF, onComplementary: 0x3D2025,
                          border: 0xB1989C, strongBorder: 0x8C6C74, secondaryAction: 0x7A384B),
                    dark: .init(background: 0x2A0E18, surface: 0x391F28, surfaceSecondary: 0x483038, text: 0xFDF0EF,
                          secondaryText: 0xBEACAE, primary: 0xF4A7A3, onPrimary: 0x2A0E18, primarySoft: 0x5D343B,
                          complementary: 0x5A2936, complementarySoft: 0x441D28, onComplementary: 0xEFB4BF,
                          border: 0x4C353D, strongBorder: 0x837379, secondaryAction: 0x9A6A67),
                    darkHigh: .init(background: 0x1B0910, surface: 0x2B1A21, surfaceSecondary: 0x3B2B31, text: 0xFFFFFF,
                          secondaryText: 0xDFDDDE, primary: 0xF6B4B1, onPrimary: 0x1B0910, primarySoft: 0x5D343B,
                          complementary: 0x4F2530, complementarySoft: 0x371821, onComplementary: 0xF6D6DC,
                          border: 0x5F5358, strongBorder: 0x989093, secondaryAction: 0x936C6A))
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

    /// My settings came from my account (SettingsBackup): use what's saved now.
    func reload() {
        let name = defaults.string(forKey: Self.nameKey).flatMap(Theme.Name.init) ?? .roseGarden
        let high: Theme.Contrast = defaults.bool(forKey: Self.contrastKey) ? .high : .regular
        let saved = defaults.string(forKey: Self.modeKey).flatMap(Theme.Mode.init) ?? .phone
        if choice != name { choice = name }
        if contrast != high { contrast = high }
        if mode != saved { mode = saved }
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
