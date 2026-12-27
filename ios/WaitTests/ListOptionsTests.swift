import XCTest
@testable import Wait

/// 🎛 View & filter (66): sorts, the chips under search, and what grid cards show.
final class ListOptionsTests: XCTestCase {
    private func recipes() -> ItemList {
        var addOns = ListAddOns(stages: StageSet.ready.first { $0.name == "Recipes" }!.fresh())
        addOns.recipe = true
        addOns.tags = true
        var list = ItemList(name: "Recipes", kind: .ideas)
        list.addOns = addOns
        return list
    }

    func testAPeekForCardsWithNoPicture() {
        var soup = ListEntry(listId: "r", text: "Caldo de res")
        XCTAssertNil(ListOptions.preview(soup))
        soup.note = "  Receta de mamá "
        XCTAssertEqual(ListOptions.preview(soup), "Receta de mamá")
        soup.ingredients = ["Beef shank", " ", "Corn"]
        XCTAssertEqual(ListOptions.preview(soup), "Beef shank, Corn")
        soup.steps = ["Brown the beef.", "Add water.", "Simmer 2 hours.", "Add the corn."]
        XCTAssertEqual(ListOptions.preview(soup), "Brown the beef. Add water. Simmer 2 hours.")
    }

    func testSortsFitTheList() {
        var plain = ItemList(name: "Errands", kind: .ideas)
        plain.addOns = ListAddOns()
        XCTAssertEqual(ListOptions.orders(plain), [.usual, .newest])
        let list = recipes()
        XCTAssertEqual(ListOptions.orders(list), [.usual, .mostDone, .newest])
        XCTAssertEqual(ListOptions.label(.mostDone, list: list), "Most made")
    }

    func testMostMadeAndNewest() {
        var a = ListEntry(listId: "r", text: "Tinga")
        a.timesDone = 2
        a.createdAt = Date(timeIntervalSince1970: 100)
        var b = ListEntry(listId: "r", text: "Caldo")
        b.timesDone = 5
        b.createdAt = Date(timeIntervalSince1970: 50)
        var c = ListEntry(listId: "r", text: "Ranch")
        c.createdAt = Date(timeIntervalSince1970: 200)
        func names(_ order: ListItems.Order) -> [String] {
            ListItems.filtered([a, b, c], query: "", show: .all, tags: [], order: order, scales: []).map(\.text)
        }
        XCTAssertEqual(names(.mostDone), ["Caldo", "Tinga", "Ranch"])
        XCTAssertEqual(names(.newest), ["Ranch", "Tinga", "Caldo"])
    }

    func testChipsUnderSearchForWhatsOn() {
        let list = recipes()
        XCTAssertTrue(ListOptions.active(list, order: .usual, tags: [], values: [:]).isEmpty)
        let on = ListOptions.active(list, order: .mostDone, tags: ["quick", "air fryer"], values: [:])
        XCTAssertEqual(on.map(\.label), ["Most made", "🏷 air fryer", "🏷 quick"])
        XCTAssertEqual(on.first?.kind, .order)
        XCTAssertEqual(on.last?.kind, .tag("quick"))
    }

    func testCardPartsAreRememberedForEachList() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ListOptionsTests"))
        defaults.removePersistentDomain(forName: "ListOptionsTests")
        XCTAssertEqual(ListOptions.hiddenParts("a", defaults: defaults), [])
        ListOptions.setHiddenParts("a", [.preview], defaults: defaults)
        XCTAssertEqual(ListOptions.hiddenParts("a", defaults: defaults), [.preview])
        XCTAssertEqual(ListOptions.hiddenParts("b", defaults: defaults), [])
        ListOptions.setHiddenParts("a", [], defaults: defaults)
        XCTAssertNil(defaults.object(forKey: "listCardHide.a"))
    }

    func testEveryListButAPlainDiaryOffersTheGrid() {
        XCTAssertTrue(ListOptions.offersGrid(recipes()))
        var diary = ItemList(name: "Diary", kind: .ideas)
        diary.addOns = ListAddOns().with(diary: true)
        XCTAssertFalse(ListOptions.offersGrid(diary))
        diary.addOns = ListAddOns().with(diary: true).with(photos: true)
        XCTAssertTrue(ListOptions.offersGrid(diary))
    }
}
