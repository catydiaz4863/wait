import XCTest
@testable import Wait

/// The chat fills lists (60): only the add-ons a list has on; the rest goes in the note.
final class ListFillTests: XCTestCase {
    private let stages = [ListStage(id: "idea", name: "Idea"), ListStage(id: "bought", name: "Bought"),
                          ListStage(id: "given", name: "Given", finished: true)]
    private let format = OwnField(id: "fmt", name: "Format", kind: .pickOne, choices: ["Kindle", "Hardcover"])
    private let author = OwnField(id: "au", name: "Author")

    private func gifts() -> ItemList {
        var list = ItemList(name: "Holiday gifts", kind: .ideas)
        var addOns = ListAddOns(link: true, forWho: true, stages: stages)
        addOns.price = true
        list.addOns = addOns
        return list
    }

    func testDescribesAddOnsAndWhatThingsHold() {
        let features = gifts().features
        XCTAssertEqual(ListFill.fields(features), ["price", "for who", "link", "stages: Idea, Bought, Given"])
        var books = ListAddOns(own: [author, format])
        books.recipe = false
        XCTAssertEqual(ListFill.fields(books), ["Author (text)", "Format (one of: Kindle, Hardcover)"])
        var candle = ListEntry(listId: "l", text: "Candle"); candle.forWho = "Maya"; candle.price = 2400
        XCTAssertEqual(ListFill.details(candle, features: features), "for Maya · $24 · Idea")
    }

    func testFillsOnlyWhatTheListHas() {
        let now = Date()
        let action = ListAction(type: .add, listRef: "l1", text: "Candle set")
        var sent = action
        sent.price = 24
        sent.forWho = "Maya"
        sent.link = "https://etsy.com/listing/candle"
        sent.quantity = 2
        sent.stage = "idea"
        sent.fields = [.init(name: "Shop", value: "Etsy")]
        var entry = ListEntry(listId: "l", text: "Candle set")
        ListFill.apply(sent, to: &entry, features: gifts().features, now: now)
        XCTAssertEqual(entry.price, 2400)
        XCTAssertEqual(entry.forWho, "Maya")
        XCTAssertEqual(entry.link, "https://etsy.com/listing/candle")
        XCTAssertNil(entry.quantity)              // no "How many" on this list…
        XCTAssertEqual(entry.stage, "idea")
        XCTAssertEqual(entry.note, "× 2 · Shop: Etsy")  // …so it goes in the note

        // A list with nothing on: everything is in the note, nothing turned on, except a
        // link, which always goes in the link (never a long address in the note).
        var plain = ListEntry(listId: "l", text: "Candle set")
        ListFill.apply(sent, to: &plain, features: ListAddOns(), now: now)
        XCTAssertNil(plain.price)
        XCTAssertNil(plain.forWho)
        XCTAssertEqual(plain.link, "https://etsy.com/listing/candle")
        XCTAssertEqual(plain.note, "$24 · for Maya · × 2 · Shop: Etsy")
    }

    func testNoteLinksShowAsSiteNames() {
        XCTAssertEqual(ListItems.shortNote("From TikTok https://www.tiktok.com/t/ZPFq4gA6n/"), "From TikTok")
        XCTAssertEqual(ListItems.shortNote("Saved https://www.youtube.com/watch?v=abc"), "Saved YouTube")
        XCTAssertEqual(ListItems.shortNote("Receta de mamá"), "Receta de mamá")
        XCTAssertNil(ListItems.shortNote("  "))
        let parts = ListItems.noteParts("From TikTok https://vm.tiktok.com/x")
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.last?.text, "")
        XCTAssertNotNil(parts.last?.url)
    }

    func testRecipeAmountColumnFitsTheAmounts() {
        XCTAssertEqual(RecipeView.amountWidth(["Salt", "Pepper"]), 0)
        XCTAssertLessThan(RecipeView.amountWidth(["6 corn tortillas"]), RecipeView.amountWidth(["1 ½ cups flour"]))
        XCTAssertLessThanOrEqual(RecipeView.amountWidth(["12 ounces of something very long"]), 80)
    }

    func testOwnFieldsAndRecipes() {
        var books = ListAddOns(own: [author, format])
        var sent = ListAction(type: .update, entryRef: "e1")
        sent.fields = [.init(name: "author", value: "Susanna Clarke"), .init(name: "Format", value: "kindle")]
        var piranesi = ListEntry(listId: "l", text: "Piranesi")
        ListFill.apply(sent, to: &piranesi, features: books, now: Date())
        XCTAssertEqual(piranesi.fieldValues, ["au": "Susanna Clarke", "fmt": "Kindle"])
        sent.fields = [.init(name: "Format", value: "Audiobook")]  // not one of its choices
        ListFill.apply(sent, to: &piranesi, features: books, now: Date())
        XCTAssertEqual(piranesi.fieldValues?["fmt"], "Kindle")

        books.recipe = true
        var recipe = ListAction(type: .add, text: "Birria Tacos")
        recipe.ingredients = ["3 lb chuck roast", " ", "Salt"]
        recipe.steps = ["Toast the chiles", "Braise"]
        recipe.minutes = 180
        recipe.serves = 6
        var tacos = ListEntry(listId: "l", text: "Birria Tacos")
        ListFill.apply(recipe, to: &tacos, features: books, now: Date())
        XCTAssertEqual(tacos.ingredients, ["3 lb chuck roast", "Salt"])
        XCTAssertEqual(tacos.steps?.count, 2)
        XCTAssertEqual(tacos.minutes, 180)
        var noted = ListEntry(listId: "l", text: "Birria Tacos")
        ListFill.apply(recipe, to: &noted, features: ListAddOns(), now: Date())
        XCTAssertEqual(noted.note, "3 lb chuck roast, Salt")
        XCTAssertNil(noted.ingredients)
    }

    func testUpdateMovesStageAndSetsPrice() {
        let list = gifts()
        var tickets = ListEntry(listId: list.id, text: "Concert tickets"); tickets.forWho = "Maya"; tickets.stage = "idea"
        var context = ListContext()
        context.lists["l1"] = list
        context.entries["e1"] = tickets
        var action = ListAction(type: .update, entryRef: "e1")
        action.stage = "Bought"
        action.price = 90
        let result = CaptureMapper.listChanges([action, action], context: context, existing: [list], now: Date())
        XCTAssertEqual(result.changes.count, 1)
        let change = result.changes[0]
        XCTAssertEqual(change.kind, .updated)
        XCTAssertEqual(change.after.stage, "bought")
        XCTAssertEqual(change.after.price, 9000)
        XCTAssertEqual(change.before?.price, nil)
        XCTAssertEqual(ListFill.summary(change), "→ Bought · $90")

        // Nothing new: nothing to undo, so no change.
        var same = ListAction(type: .update, entryRef: "e1")
        same.forWho = "Maya"
        XCTAssertTrue(CaptureMapper.listChanges([same], context: context, existing: [list], now: Date()).changes.isEmpty)
    }

    func testOlderServerAnswersStillDecode() throws {
        let json = #"{"type":"add","listRef":"l1","text":"Milk"}"#
        let action = try JSONDecoder().decode(ListAction.self, from: Data(json.utf8))
        XCTAssertEqual(action.price, 0)
        XCTAssertEqual(action.fields, [])
        let update = try JSONDecoder().decode(ListAction.self, from: Data(#"{"type":"update","entryRef":"e1","price":28,"fields":[{"name":"A","value":"b"}]}"#.utf8))
        XCTAssertEqual(update.type, .update)
        XCTAssertEqual(update.price, 28)
    }
}

/// 61: the chat opened on a thing knows which one.
final class ChatHandOffTests: XCTestCase {
    func testOpenThingGoesWithTheList() {
        let list = ItemList(name: "Recipes")
        let caldo = ListEntry(listId: list.id, text: "Caldo de res")
        let context = ListContext.build(lists: [list], entries: [caldo])
        let screen = ChatScreen.entry(id: caldo.id, listId: list.id, name: "Caldo de res", listName: "Recipes")
        XCTAssertEqual(screen.wire(lists: context), .init(kind: "list", list: "l1", entry: "e1"))
        XCTAssertEqual(screen.pill, "Caldo de res · Recipes")
        XCTAssertEqual(screen.listId, list.id)
        XCTAssertEqual(ChatScreen.list(id: list.id, name: "Recipes").wire(lists: context), .init(kind: "list", list: "l1"))
        XCTAssertNil(ChatScreen.home.pill)
    }
}
