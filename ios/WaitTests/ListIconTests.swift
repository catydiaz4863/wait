import XCTest
@testable import Wait

/// List icons: wait.'s guess from the name, or an icon, an emoji, or nothing I pick.
final class ListIconTests: XCTestCase {
    func testGuessesFromTheName() {
        XCTAssertEqual(ListIconGuess.symbol(for: "Recipes"), "frying.pan")
        XCTAssertEqual(ListIconGuess.symbol(for: "Groceries"), "cart")
        XCTAssertEqual(ListIconGuess.symbol(for: "2027 - Vision Board Party 🍒"), "party.popper")
        XCTAssertEqual(ListIconGuess.symbol(for: "2026 - App Feedback"), "bubble.left.and.bubble.right")
        XCTAssertEqual(ListIconGuess.symbol(for: "Movies to watch"), "film")
        XCTAssertNil(ListIconGuess.symbol(for: "Stuff"))
    }

    func testWholeWordsOnly() {
        // "showers" isn't a show, "happy" isn't an app.
        XCTAssertNil(ListIconGuess.symbol(for: "Happy showers"))
    }

    func testNoIconPickedUsesTheGuessThenTheKind() {
        XCTAssertEqual(ItemList(name: "Recipes", kind: .general).look, .symbol("frying.pan"))
        XCTAssertEqual(ItemList(name: "Stuff", kind: .places).look, .symbol("fork.knife"))
    }

    func testPickedIconEmojiOrNone() {
        XCTAssertEqual(ItemList(name: "Recipes", icon: "star").look, .symbol("star"))
        XCTAssertEqual(ItemList(name: "Recipes", icon: "🍒").look, .emoji("🍒"))
        XCTAssertEqual(ItemList(name: "Recipes", icon: "👩🏻‍💻").look, .emoji("👩🏻‍💻"))
        XCTAssertEqual(ItemList(name: "Recipes", icon: ItemList.noIcon).look, ItemList.Look.none)
        // Places that can only draw a symbol still get one.
        XCTAssertEqual(ItemList(name: "Recipes", icon: "🍒").symbol, "frying.pan")
    }

    func testLastEmojiTyped() {
        XCTAssertEqual(ListIconPicker.lastEmoji(in: "abc🍒"), "🍒")
        XCTAssertEqual(ListIconPicker.lastEmoji(in: "🍒👍🏽"), "👍🏽")
        XCTAssertNil(ListIconPicker.lastEmoji(in: "abc 123"))
    }
}
