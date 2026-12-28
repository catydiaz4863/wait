import XCTest
@testable import Wait

/// Appearance: every theme × 2 contrasts × light/dark. Checks every look against WCAG:
/// AA (4.5:1 text, 3:1 controls) in Regular, AAA (7:1) for text in High.
final class ThemeTests: XCTestCase {
    private var looks: [(String, Theme.Tokens)] {
        Theme.Name.allCases.flatMap { name in
            [false, true].flatMap { dark in
                Theme.Contrast.allCases.map {
                    ("\(name.label) \(dark ? "dark" : "light") \($0.label)", Theme.Tokens.make(name, $0, dark: dark))
                }
            }
        }
    }

    private func assertContrast(_ a: UInt32, _ b: UInt32, atLeast ratio: Double, _ what: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        let actual = Theme.contrast(a, b)
        XCTAssertGreaterThanOrEqual(actual, ratio, "\(what): \(String(format: "%.2f", actual)):1",
                                    file: file, line: line)
    }

    func testContrastMath() {
        XCTAssertEqual(Theme.contrast(0x000000, 0xFFFFFF), 21, accuracy: 0.01)
        XCTAssertEqual(Theme.contrast(0x777777, 0x777777), 1, accuracy: 0.001)
        XCTAssertEqual(Theme.mix(0x000000, 0xFFFFFF, 0.5), 0x808080)
    }

    func testTextIsReadableInEveryLook() {
        for (look, t) in looks {
            let high = look.hasSuffix(Theme.Contrast.high.label)
            let body = high ? 7.0 : 4.5
            for (bg, bgName) in [(t.background, "background"), (t.surface, "surface")] {
                assertContrast(t.text, bg, atLeast: body, "\(look) text on \(bgName)")
                assertContrast(t.secondaryText, bg, atLeast: body, "\(look) secondary text on \(bgName)")
                assertContrast(t.primary, bg, atLeast: body, "\(look) primary on \(bgName)")
                assertContrast(t.onComplementary, bg, atLeast: body, "\(look) complementary text on \(bgName)")
            }
            assertContrast(t.secondaryText, t.surfaceSecondary, atLeast: body, "\(look) secondary text on chips")
            assertContrast(t.text, t.surfaceSecondary, atLeast: body, "\(look) text on chips")
            assertContrast(t.onPrimary, t.primary, atLeast: body, "\(look) button text")
            assertContrast(t.onPrimarySoft, t.primarySoft, atLeast: body, "\(look) text on soft color")
            assertContrast(t.onComplementary, t.complementary, atLeast: body, "\(look) complementary text on its color")
            assertContrast(t.onComplementary, t.complementarySoft, atLeast: body, "\(look) Up next card")
            assertContrast(0xFFFFFF, t.secondaryAction, atLeast: 4.5, "\(look) swipe action label")
            assertContrast(0xFFFFFF, t.status.doneAction, atLeast: 4.5, "\(look) Done swipe")
            assertContrast(0xFFFFFF, t.status.dropAction, atLeast: 4.5, "\(look) Drop swipe")
        }
    }

    func testControlsStandOut() {
        for (look, t) in looks {
            assertContrast(t.strongBorder, t.background, atLeast: 3, "\(look) field edge")
            assertContrast(t.activeNavigation, t.surface, atLeast: 3, "\(look) selected tab")
            assertContrast(t.inactiveNavigation, t.surface, atLeast: 3, "\(look) other tabs")
            assertContrast(t.icon, t.surface, atLeast: 3, "\(look) icons")
            // Ale: a habit done today has to look clearly different from one not done yet.
            assertContrast(t.primary, t.surfaceSecondary, atLeast: 3, "\(look) habit done vs not yet")
        }
    }

    func testStatusColorsDontChangeWithTheTheme() {
        for contrast in Theme.Contrast.allCases {
            for dark in [false, true] {
                let statuses = Theme.Name.allCases.map { Theme.Tokens.make($0, contrast, dark: dark).status }
                XCTAssertTrue(statuses.allSatisfy { $0 == statuses[0] })
            }
        }
        for (look, t) in looks {
            let s = t.status
            let min = look.hasSuffix(Theme.Contrast.high.label) ? 7.0 : 4.5
            for (color, name) in [(s.success, "success"), (s.warning, "warning"), (s.error, "error"),
                                  (s.urgent, "urgent"), (s.tentative, "tentative"), (s.now, "now")] {
                assertContrast(color, t.background, atLeast: min, "\(look) \(name)")
                assertContrast(color, t.surface, atLeast: min, "\(look) \(name) on cards")
            }
        }
    }

    func testDarkKeepsTheThemesColors() {
        for name in Theme.Name.allCases {
            let dark = Theme.Tokens.make(name, .regular, dark: true)
            XCTAssertEqual(dark.primary, name.spec.dark.primary, name.label)
            XCTAssertLessThan(Theme.contrast(dark.background, 0x000000), 2, "\(name.label) is dark")
            XCTAssertNotEqual(dark.complementary, dark.surface, "\(name.label) highlight shows")
        }
    }

    func testHighContrastKeepsTheThemeAndDeepens() {
        for name in Theme.Name.allCases {
            let regular = Theme.Tokens.make(name, .regular), high = Theme.Tokens.make(name, .high)
            XCTAssertEqual(regular.complementary, high.complementary, "\(name.label) keeps its highlight")
            XCTAssertGreaterThan(Theme.contrast(high.text, high.background), Theme.contrast(regular.text, regular.background))
            XCTAssertGreaterThan(Theme.contrast(high.secondaryText, high.surface),
                                 Theme.contrast(regular.secondaryText, regular.surface))
            XCTAssertGreaterThan(Theme.contrast(high.border, high.surface), Theme.contrast(regular.border, regular.surface))
        }
    }

    func testRoseGardenIsFromTheBoard() {
        let spec = Theme.Name.roseGarden.spec
        XCTAssertEqual(spec.swatches, [0xF6E8E1, 0xEDC0C3, 0xC4647E, 0x787F64, 0x4C1C2A])
        XCTAssertEqual(Theme.Tokens.make(.roseGarden, .regular).background, 0xFDF5F4)
        XCTAssertEqual(Theme.Name.allCases.count, 21)
    }

    func testBoldThemesAreTheirOwnGroup() {
        XCTAssertEqual(Theme.Name.bold.count, 11)
        XCTAssertEqual(Set(Theme.Name.soft + Theme.Name.bold), Set(Theme.Name.allCases))
        XCTAssertTrue(Theme.Name.soft.contains(.roseGarden))
        XCTAssertEqual(Theme.Name.lotusLagoon.spec.swatches.first, 0x015C6B)
        // Every theme has its own icon name, and they're all different.
        let icons = Theme.Name.allCases.compactMap(\.iconName)
        XCTAssertEqual(Set(icons).count, Theme.Name.allCases.count - 1)
    }

    func testDefaultsAndRemembering() {
        let defaults = UserDefaults(suiteName: "ThemeTests.\(UUID())")!
        let fresh = ThemeSettings(defaults: defaults)
        XCTAssertEqual(fresh.choice, .roseGarden)
        XCTAssertEqual(fresh.contrast, .regular)
        XCTAssertEqual(fresh.mode, .phone)

        fresh.choice = .sugarTide
        fresh.contrast = .high
        fresh.mode = .dark
        XCTAssertEqual(fresh.light, Theme.Tokens.make(.sugarTide, .high))
        XCTAssertEqual(fresh.dark, Theme.Tokens.make(.sugarTide, .high, dark: true))

        let restarted = ThemeSettings(defaults: defaults)
        XCTAssertEqual(restarted.choice, .sugarTide)
        XCTAssertEqual(restarted.contrast, .high)
        XCTAssertEqual(restarted.mode, .dark)
    }

    func testEarlierPicksCarryOver() {
        let defaults = UserDefaults(suiteName: "ThemeTests.\(UUID())")!
        // Saved by the first themes: each moves to the closest new one.
        for (old, new) in [("rose", Theme.Name.roseGarden), ("sage", .emeraldHoney), ("blue", .velvetDusk), ("paper", .pure)] {
            defaults.set(old, forKey: "themeName")
            XCTAssertEqual(ThemeSettings(defaults: defaults).choice, new, old)
        }
    }
}
