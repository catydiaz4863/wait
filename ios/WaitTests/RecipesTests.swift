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

/// 62: recipes that are easy to read, in English, Spanish and Spanglish.
final class RecipeReadingTests: XCTestCase {
    private func split(_ line: String) -> [String?] {
        let out = Recipes.split(line)
        return [out.amount, out.name]
    }

    func testAmountsGoOnTheSide() {
        XCTAssertEqual(split("2 chayotes medianos"), ["2", "chayotes medianos"])
        XCTAssertEqual(split("1 o 2 camotes medianos"), ["1–2", "camotes medianos"])
        XCTAssertEqual(split("1-2 limones"), ["1–2", "limones"])
        XCTAssertEqual(split("medio kilo de carne de res"), ["½ kilo", "carne de res"])
        XCTAssertEqual(split("2 cucharadas de aceite"), ["2 cdas", "aceite"])
        XCTAssertEqual(split("1 1/2 tazas de harina"), ["1 ½ tazas", "harina"])
        XCTAssertEqual(split("1/2 cup rice"), ["½ cup", "rice"])
        XCTAssertEqual(split("2 lb beef shank"), ["2 lb", "beef shank"])
        XCTAssertEqual(split("Sal al gusto"), ["al gusto", "Sal"])
        XCTAssertEqual(split("salt to taste"), ["to taste", "salt"])
        XCTAssertEqual(split("una taza de leche"), ["1 taza", "leche"])
    }

    func testNoAmountStaysAsIs() {
        XCTAssertEqual(split("Fresh cilantro"), [nil, "Fresh cilantro"])
        XCTAssertEqual(split("un poco de sal"), [nil, "un poco de sal"])
        XCTAssertEqual(split("Knorr Tomate"), [nil, "Knorr Tomate"])
    }

    func testStepsFindTheirIngredients() {
        let ingredients = ["3 zanahorias", "2 elotes cortados en trozos", "2 papas", "Sal al gusto",
                           "1 plátano macho maduro", "2 limones", "Cilantro al gusto"]
        XCTAssertEqual(Recipes.used(in: "Agrega las zanahorias, los elotes y las papas. Cocina 20 min.", ingredients: ingredients),
                       ["3 zanahorias", "2 elotes", "2 papas"])
        // Accents and plurals don't matter; "al gusto" has no amount on its pill.
        XCTAssertEqual(Recipes.used(in: "Añade el platano, el jugo de limón y el cilantro.", ingredients: ingredients),
                       ["1 plátano", "2 limones", "Cilantro"])
        XCTAssertEqual(Recipes.used(in: "Deja reposar 10 min.", ingredients: ingredients), [])
    }
}
