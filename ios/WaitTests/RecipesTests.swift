import XCTest
@testable import Wait

/// 🍳 Recipes (59.3, 59.4): pasting fills ingredients and steps; groceries aren't doubled.
final class RecipesTests: XCTestCase {
    func testPastedBlockBecomesOnePerLine() {
        XCTAssertEqual(Recipes.lines("• 3 lb chuck roast\n\n- 4 guajillo chiles\n  Salt "),
                       ["3 lb chuck roast", "4 guajillo chiles", "Salt"])
        XCTAssertEqual(Recipes.lines("1. Toast the chiles\nStep 2: Blend\n3) Braise", numbered: true),
                       ["Toast the chiles", "Blend", "Braise"])
        // Ingredients keep their amounts.
        XCTAssertEqual(Recipes.lines("2 limes"), ["2 limes"])
    }

    func testTimesAndSummary() {
        XCTAssertEqual(Recipes.time(45), "45 min")
        XCTAssertEqual(Recipes.time(180), "3 hr")
        XCTAssertEqual(Recipes.time(90), "1 hr 30 min")
        var tacos = ListEntry(listId: "r", text: "Birria Tacos")
        XCTAssertNil(Recipes.summary(tacos))
        tacos.ingredients = ["a", "b"]
        tacos.minutes = 180
        tacos.serves = 6
        XCTAssertEqual(Recipes.summary(tacos), "2 ingredients · ⏱ 3 hr")
        XCTAssertEqual(Recipes.chips(tacos), ["⏱ 3 hr", "🍽 Serves 6"])
    }

    func testSameThingOnTheGroceryList() {
        XCTAssertEqual(Recipes.key("2 Ancho chiles"), Recipes.key("ancho chiles"))
        XCTAssertEqual(Recipes.key("3 lb chuck roast"), "chuck roast")
        XCTAssertNotEqual(Recipes.key("limes"), Recipes.key("lemons"))
    }

    func testShoppingListsFirst() {
        let todo = ItemList(name: "To do")
        let groceries = ItemList(name: "Groceries", kind: .shopping)
        XCTAssertEqual(Recipes.targets([todo, groceries]).map(\.name), ["Groceries", "To do"])
    }
}
