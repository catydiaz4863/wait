import XCTest
@testable import Wait

/// Color themes: rose stays the look I already have; the others are built the same way.
final class ThemeTests: XCTestCase {
    func testMix() {
        XCTAssertEqual(Theme.mix(0x000000, 0xFFFFFF, 0.5), 0x808080)
        XCTAssertEqual(Theme.mix(0x112233, 0x112233, 0.7), 0x112233)
        XCTAssertEqual(Theme.mix(0x102030, 0xFFFFFF, 0), 0x102030)
    }

    func testRoseKeepsTheBrandColors() {
        let light = Theme.Tokens.light(Theme.Name.rose.regular)
        XCTAssertEqual(light.background, 0xFAF5F6)
        XCTAssertEqual(light.accent, 0x693747)  // burgundy
        XCTAssertEqual(light.brandSurface, 0xE9CED5)  // dusty pink

        let dark = Theme.Tokens.dark(Theme.Name.rose.regular)
        XCTAssertEqual(dark.background, 0x30252A)  // dark plum
        XCTAssertEqual(dark.accent, 0xE9CED5)
        XCTAssertEqual(dark.text, 0xFAF5F6)
    }

    func testEveryThemeHasBothContrasts() {
        for name in Theme.Name.allCases {
            XCTAssertNotEqual(name.regular, name.high, name.label)
            XCTAssertNotEqual(Theme.Tokens.dark(name.regular).background, Theme.Tokens.light(name.regular).background)
        }
    }

    func testMoreContrastLightensTheSoftColors() {
        let regular = Theme.Tokens.light(Theme.Name.sage.high)
        let airy = Theme.Tokens.light(Theme.Name.sage.high, airy: true)
        func lightness(_ c: UInt32) -> UInt32 { ((c >> 16) & 0xFF) + ((c >> 8) & 0xFF) + (c & 0xFF) }
        XCTAssertGreaterThan(lightness(airy.brandSurface), lightness(regular.brandSurface))
        XCTAssertGreaterThan(lightness(airy.chip), lightness(regular.chip))
        XCTAssertEqual(airy.accent, regular.accent)  // the deep color stays deep
    }

    func testStartsInLightMode() {
        let defaults = UserDefaults(suiteName: "ThemeTests.\(UUID())")!
        XCTAssertEqual(ThemeSettings(defaults: defaults).appearance, .light)
    }

    func testChoiceIsRemembered() {
        let defaults = UserDefaults(suiteName: "ThemeTests.\(UUID())")!
        XCTAssertEqual(ThemeSettings(defaults: defaults).choice, .rose)
        ThemeSettings(defaults: defaults).choice = .sage
        XCTAssertEqual(ThemeSettings(defaults: defaults).choice, .sage)
    }
}
