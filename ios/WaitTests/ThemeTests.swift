import XCTest
@testable import Wait

/// Appearance: 4 themes × 2 contrasts. Checks every look against WCAG:
/// AA (4.5:1 text, 3:1 large/controls) in Regular, AAA (7:1) for text in High.
final class ThemeTests: XCTestCase {
    private var looks: [(String, Theme.Tokens)] {
        Theme.Name.allCases.flatMap { name in
            Theme.Contrast.allCases.map { ("\(name.label) \($0.label)", Theme.Tokens.make(name, $0)) }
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
        }
    }

    func testControlsStandOut() {
        for (look, t) in looks {
            assertContrast(t.strongBorder, t.background, atLeast: 3, "\(look) field edge")
            assertContrast(t.activeNavigation, t.surface, atLeast: 3, "\(look) selected tab")
            assertContrast(t.inactiveNavigation, t.surface, atLeast: 3, "\(look) other tabs")
            assertContrast(t.icon, t.surface, atLeast: 3, "\(look) icons")
        }
    }

    func testStatusColorsDontChangeWithTheTheme() {
        for contrast in Theme.Contrast.allCases {
            let statuses = Set(Theme.Name.allCases.map { Theme.Tokens.make($0, contrast).status.error })
            XCTAssertEqual(statuses.count, 1)
        }
        for (look, t) in looks {
            let s = t.status
            let min = look.hasSuffix(Theme.Contrast.high.label) ? 7.0 : 4.5
            for (color, name) in [(s.success, "success"), (s.warning, "warning"), (s.error, "error"),
                                  (s.urgent, "urgent"), (s.tentative, "tentative"), (s.now, "now")] {
                assertContrast(color, t.background, atLeast: min, "\(look) \(name)")
            }
        }
    }

    func testHighContrastKeepsTheThemeAndDeepens() {
        for name in Theme.Name.allCases {
            let regular = Theme.Tokens.make(name, .regular), high = Theme.Tokens.make(name, .high)
            XCTAssertEqual(regular.primarySoft, high.primarySoft, "\(name.label) keeps its soft color")
            XCTAssertEqual(regular.complementary, high.complementary, "\(name.label) keeps its highlight")
            XCTAssertGreaterThan(Theme.contrast(high.text, high.background), Theme.contrast(regular.text, regular.background))
            XCTAssertGreaterThan(Theme.contrast(high.secondaryText, high.surface),
                                 Theme.contrast(regular.secondaryText, regular.surface))
            XCTAssertGreaterThan(Theme.contrast(high.border, high.surface), Theme.contrast(regular.border, regular.surface))
        }
    }

    func testRoseMatchaKeepsTheBrandColors() {
        let t = Theme.Tokens.make(.roseMatcha, .regular)
        XCTAssertEqual(t.background, 0xFAF5F6)
        XCTAssertEqual(t.primary, 0x693747)  // burgundy
        XCTAssertEqual(t.primarySoft, 0xE9CED5)  // dusty pink
        XCTAssertEqual(t.complementary, 0xBBC8AE)  // matcha
        XCTAssertEqual(Theme.Name.roseMatcha.spec.signature, [0xE9CED5, 0xBBC8AE, 0x693747])
    }

    func testDefaultsAndRemembering() {
        let defaults = UserDefaults(suiteName: "ThemeTests.\(UUID())")!
        let fresh = ThemeSettings(defaults: defaults)
        XCTAssertEqual(fresh.choice, .roseMatcha)
        XCTAssertEqual(fresh.contrast, .regular)

        fresh.choice = .blueberryMilk
        fresh.contrast = .high
        XCTAssertEqual(fresh.tokens, Theme.Tokens.make(.blueberryMilk, .high))

        let restarted = ThemeSettings(defaults: defaults)
        XCTAssertEqual(restarted.choice, .blueberryMilk)
        XCTAssertEqual(restarted.contrast, .high)
    }

    func testEarlierPicksCarryOver() {
        let defaults = UserDefaults(suiteName: "ThemeTests.\(UUID())")!
        defaults.set("sage", forKey: "themeName")  // saved by the first version of themes
        XCTAssertEqual(ThemeSettings(defaults: defaults).choice, .oliveHoney)
    }
}
