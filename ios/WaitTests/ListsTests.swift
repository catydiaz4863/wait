import XCTest
@testable import Wait

final class ListsTests: XCTestCase {
    private var store: ItemStore!

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty())
    }

    func testOpenThingsFirstThenCheckedOff() {
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        let eggs = store.addEntry("Eggs", to: groceries)!
        store.addEntry("Milk", to: groceries)
        store.addEntry("   ", to: groceries)  // ignored
        store.toggle(store.entries.first { $0.id == eggs.id }!)

        XCTAssertEqual(store.entries(in: groceries).map(\.text), ["Milk", "Eggs"])
        XCTAssertEqual(store.openCount(in: groceries), 1)

        store.clearDone(in: groceries)
        XCTAssertEqual(store.entries(in: groceries).map(\.text), ["Milk"])
    }

    func testShoppingListsGroupByStore() {
        let entries = [
            ListEntry(listId: "l", text: "Conditioner", store: "target"),
            ListEntry(listId: "l", text: "Eggs"),
            ListEntry(listId: "l", text: "Tortillas", store: "H-E-B"),
            ListEntry(listId: "l", text: "Charger", store: "Target"),
        ]
        let groups = ListDetailView.groups(entries, byStore: true)
        XCTAssertEqual(groups.map(\.title), ["H-E-B", "Target", "Anywhere"])
        XCTAssertEqual(groups[1].entries.map(\.text), ["Conditioner", "Charger"])

        XCTAssertEqual(ListDetailView.groups(entries, byStore: false).count, 1)
        XCTAssertTrue(ListDetailView.groups([], byStore: true).isEmpty)
    }

    // MARK: - The chat and lists

    func testListContextSendsOpenEntriesWithRefs() {
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        store.addEntry("Eggs", to: groceries)
        let milk = store.addEntry("Milk", to: groceries, store: "Target")!
        store.toggle(store.entries.first { $0.text == "Eggs" }!)

        let context = ListContext.build(lists: store.lists, entries: store.entries)

        XCTAssertEqual(context.wire, [
            ExistingList(ref: "l1", name: "Groceries", kind: "shopping",
                         entries: [.init(ref: "e1", text: "Milk", store: "Target")]),
        ])
        XCTAssertEqual(context.entries["e1"]?.id, milk.id)
    }

    func testCaptureAddsChecksAndUndoes() {
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        store.addEntry("Milk", to: groceries)
        let context = ListContext.build(lists: store.lists, entries: store.entries)
        let now = Date()

        let plan = CaptureService.Plan(actions: [], summary: "", question: "", listActions: [
            ListAction(type: .add, listRef: "l1", text: "Conditioner", store: "Target"),
            ListAction(type: .check, entryRef: "e1"),
            ListAction(type: .check, entryRef: "e1"),  // same thing twice: once
            ListAction(type: .add, newList: "Restaurants to try", newListKind: "places", text: "Los Mariscos"),
            ListAction(type: .add, newList: "restaurants to try", text: "Bavel"),  // same new list
            ListAction(type: .add, listRef: "l9", text: "Ghost"),  // unknown list
        ])
        let result = CaptureMapper.result(
            of: plan, context: [:], lists: context, existingLists: store.lists, now: now, calendar: .current)

        XCTAssertEqual(result.newLists.map(\.name), ["Restaurants to try"])
        XCTAssertEqual(result.newLists.first?.kind, .places)
        XCTAssertEqual(result.listChanges.map(\.kind), [.added, .checked, .added, .added])
        XCTAssertFalse(result.isEmpty)

        store.applyCapture(result)
        XCTAssertEqual(store.lists.count, 2)
        XCTAssertEqual(store.entries(in: groceries).map(\.text), ["Conditioner", "Milk"])
        XCTAssertEqual(store.entries.first { $0.text == "Conditioner" }?.store, "Target")
        XCTAssertEqual(store.entries.first { $0.text == "Milk" }?.isDone, true)
        XCTAssertEqual(store.entries.filter { $0.listId == result.newLists[0].id }.count, 2)

        store.undoCapture(result)
        XCTAssertEqual(store.lists.map(\.name), ["Groceries"])
        XCTAssertEqual(store.entries.map(\.text), ["Milk"])
        XCTAssertEqual(store.entries.first?.isDone, false)
    }

    func testNewListWithAnExistingNameIsReused() {
        let restaurants = store.createList(name: "Restaurants to try", kind: .places)
        let plan = CaptureService.Plan(actions: [], summary: "", question: "", listActions: [
            ListAction(type: .add, newList: "Restaurants To Try", text: "Bavel"),
        ])
        let result = CaptureMapper.result(
            of: plan, context: [:], lists: ListContext.build(lists: store.lists, entries: store.entries),
            existingLists: store.lists, now: Date(), calendar: .current)

        XCTAssertTrue(result.newLists.isEmpty)
        XCTAssertEqual(result.listChanges.first?.list.id, restaurants.id)
    }

    func testDecodesListActionsWithMissingFields() throws {
        let json = #"{"type":"add","listRef":"l2","text":"Eggs"}"#
        let action = try JSONDecoder().decode(ListAction.self, from: Data(json.utf8))
        XCTAssertEqual(action, ListAction(type: .add, listRef: "l2", text: "Eggs"))
    }
}
