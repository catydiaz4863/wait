import XCTest
@testable import Wait

/// Stages (55): the list groups by stage, a swipe moves a thing along, finished is done.
final class StagesTests: XCTestCase {
    private let reading = StageSet.ready.first { $0.name == "Reading" }!.stages

    func testReadySetsEndInFinishedOnes() {
        for set in StageSet.ready {
            XCTAssertTrue(set.stages.contains(where: \.finished), set.name)
            XCTAssertFalse(set.stages[0].finished, set.name)
        }
        XCTAssertEqual(reading.map(\.name), ["Want to read", "Reading", "Read", "Didn't finish"])
        // Two lists from the same set never share ids.
        let one = StageSet.ready[0].fresh(), two = StageSet.ready[0].fresh()
        XCTAssertNotEqual(one[0].id, two[0].id)
        XCTAssertEqual(one.map(\.name), two.map(\.name))
    }

    func testWhereAThingIsAndWhatsNext() {
        var book = ListEntry(listId: "club", text: "Piranesi")
        XCTAssertEqual(ListStages.current(book, in: reading)?.name, "Want to read")
        book.isDone = true
        XCTAssertEqual(ListStages.current(book, in: reading)?.name, "Read")
        book.stage = reading[3].id
        XCTAssertEqual(ListStages.current(book, in: reading)?.name, "Didn't finish")
        // A removed stage: back to where its done-ness says.
        book.stage = "gone"
        XCTAssertEqual(ListStages.current(book, in: reading)?.name, "Read")

        XCTAssertEqual(ListStages.next(after: reading[0], in: reading)?.name, "Reading")
        XCTAssertNil(ListStages.next(after: reading[3], in: reading))
    }

    func testSectionsFollowTheSettingsOrder() {
        var a = ListEntry(listId: "club", text: "A")
        a.stage = reading[1].id
        let b = ListEntry(listId: "club", text: "B")
        var c = ListEntry(listId: "club", text: "C")
        c.isDone = true
        c.stage = reading[2].id
        var d = ListEntry(listId: "club", text: "D")
        d.isDone = true
        d.stage = reading[3].id
        let sections = ListStages.sections([a, b, c, d], stages: reading)
        XCTAssertEqual(sections.map(\.stage.name), ["Want to read", "Reading", "Read", "Didn't finish"])
        XCTAssertEqual(ListStages.finishedCounts([c, d], stages: reading), "Read 1 · Didn't finish 1")
        // Empty stages don't show.
        XCTAssertEqual(ListStages.sections([b], stages: reading).map(\.stage.name), ["Want to read"])
    }

    func testFinishedStagesAreDoneAndCheckingOffUsesThem() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let list = store.createList(name: "Book club", kind: .ideas, addOns: ListAddOns(stages: StageSet.ready[1].fresh()),
                                    keepsDone: true)
        let stages = try XCTUnwrap(list.features.liveStages)
        let book = try XCTUnwrap(store.addEntry("Piranesi", to: list))

        store.setStage(book, stages[1])
        var now = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(now.stage, stages[1].id)
        XCTAssertFalse(now.isDone)

        store.setStage(now, stages[3])
        now = try XCTUnwrap(store.entries.first)
        XCTAssertTrue(now.isDone)
        XCTAssertNotNil(now.doneAt)

        // Unchecking: back to the first stage. Checking: the first finished one.
        store.toggle(now)
        now = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(now.stage, stages[0].id)
        XCTAssertFalse(now.isDone)
        store.toggle(now)
        now = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(now.stage, stages[2].id)
        XCTAssertTrue(now.isDone)
    }

    func testOneStageIsNotStagesAndOldListsOpen() throws {
        XCTAssertNil(ListAddOns(stages: [ListStage(name: "Only")]).liveStages)
        let old = try JSONDecoder().decode(ListAddOns.self, from: Data(#"{"link":true}"#.utf8))
        XCTAssertNil(old.stages)
    }

    // MARK: Show, Fold, Hide (55.6) and +1 (55.8)

    func testLooksAndOldStages() throws {
        // Older stages have no look: finished ones fold, the rest show.
        let old = try JSONDecoder().decode([ListStage].self, from: Data(#"[{"id":"a","name":"To do"},{"id":"b","name":"Done","finished":true}]"#.utf8))
        XCTAssertEqual(old.map(\.look), [.show, .fold])
        XCTAssertNil(old[0].emoji)

        var stage = ListStage(name: "Not again", emoji: "👎", shows: .hide)
        XCTAssertTrue(stage.finished)
        XCTAssertEqual(stage.label, "👎 Not again")
        stage.look = .show
        XCTAssertFalse(stage.finished)
        // A name, an emoji or both; never neither.
        stage.name = "  "
        XCTAssertEqual(stage.label, "👎")
        XCTAssertEqual(stage.spoken, "👎")
        XCTAssertFalse(stage.isBlank)
        stage.emoji = nil
        XCTAssertTrue(stage.isBlank)

        // Round trip keeps emoji, color and look.
        let saved = ListStage(name: "Go-to", emoji: "⭐", color: "85C1A3", shows: .show)
        let back = try JSONDecoder().decode(ListStage.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(back, saved)
        XCTAssertNotNil(ListStages.hexValue(back.color))
        XCTAssertNil(ListStages.hexValue("nope"))
    }

    func testLayoutShowsFoldsAndHides() {
        let recipes = StageSet.ready.first { $0.name == "Recipes" }!.stages
        XCTAssertEqual(recipes.map(\.look), [.show, .show, .show, .hide])
        var a = ListEntry(listId: "r", text: "Caldo de res")
        a.stage = recipes[2].id
        let b = ListEntry(listId: "r", text: "Tostadas")
        var c = ListEntry(listId: "r", text: "Vodka pasta")
        c.stage = recipes[3].id
        c.isDone = true
        let layout = ListStages.layout([a, b, c], stages: recipes)
        XCTAssertEqual(layout.shown.map(\.stage.name), ["Want to try", "Go-to"])
        XCTAssertTrue(layout.folded.isEmpty)
        XCTAssertEqual(layout.hiddenCount, 1)
        XCTAssertEqual(ListStages.hiddenLine(layout), "1 hidden in 👎 Not again")

        var d = ListEntry(listId: "club", text: "Piranesi")
        d.isDone = true
        XCTAssertEqual(ListStages.layout([d], stages: reading).folded.map(\.stage.name), ["Read"])
    }

    /// Meal ideas, Cooked, Never again: a new idea doesn't push Cooked above it, and a moved
    /// stage moves its section.
    func testShownStagesKeepTheSettingsOrder() {
        var stages = [ListStage(name: "Meal ideas", shows: .show), ListStage(name: "Cooked", shows: .show),
                      ListStage(name: "Never cook again", shows: .hide)]
        var cooked = ListEntry(listId: "r", text: "Caldo")
        cooked.stage = stages[1].id
        var idea = ListEntry(listId: "r", text: "Tostadas")
        idea.stage = stages[0].id
        XCTAssertEqual(ListStages.layout([cooked, idea], stages: stages).shown.map(\.stage.name), ["Meal ideas", "Cooked"])
        stages.swapAt(0, 1)
        XCTAssertEqual(ListStages.layout([cooked, idea], stages: stages).shown.map(\.stage.name), ["Cooked", "Meal ideas"])
    }

    /// A sort works inside each stage: things keep the order they're given, done or not.
    func testSortWorksInsideEachStage() {
        let stages = [ListStage(name: "Ideas", shows: .show), ListStage(name: "Cooked", shows: .show)]
        func entry(_ text: String, _ stage: Int, done: Bool = false, made: Int) -> ListEntry {
            var e = ListEntry(listId: "r", text: text)
            e.stage = stages[stage].id
            e.isDone = done
            e.timesDone = made
            return e
        }
        let all = [entry("A", 1, made: 1), entry("B", 1, done: true, made: 5), entry("C", 0, made: 0),
                   entry("D", 1, made: 3)]
        let sorted = ListItems.filtered(all, query: "", show: .all, tags: [], order: .mostDone, scales: [])
        let layout = ListStages.layout(sorted, stages: stages)
        XCTAssertEqual(layout.shown.map(\.stage.name), ["Ideas", "Cooked"])
        XCTAssertEqual(layout.shown[1].entries.map(\.text), ["B", "D", "A"])
    }

    func testPlusOneCountsAndKeepsTheStage() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let recipes = StageSet.ready.first { $0.name == "Recipes" }!.fresh()
        var addOns = ListAddOns(stages: recipes)
        addOns.recipe = true
        let list = store.createList(name: "Recipes", kind: .ideas, addOns: addOns, keepsDone: true)
        let stages = try XCTUnwrap(list.features.liveStages)
        let soup = try XCTUnwrap(store.addEntry("Caldo de res", to: list))

        // The first time, from Want to try: it's been made.
        store.didAgain(soup)
        var now = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(now.timesDone, 1)
        XCTAssertNotNil(now.lastDoneAt)
        XCTAssertEqual(now.stage, stages[1].id)
        XCTAssertFalse(now.isDone)

        // After that the count goes up and its stage stays.
        store.setStage(now, stages[2])
        now = try XCTUnwrap(store.entries.first)
        store.didAgain(now)
        now = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(now.timesDone, 2)
        XCTAssertEqual(now.stage, stages[2].id)

        // Checking off never goes straight into a hidden stage.
        XCTAssertEqual(ItemStore.checkStage(now, stages)?.id, stages[2].id)  // Go-to stays: next is Not again
        let fresh = ListEntry(listId: list.id, text: "New")
        XCTAssertEqual(ItemStore.checkStage(fresh, stages)?.id, stages[1].id)
    }

    func testChangingALookMovesDoneness() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        var stages = StageSet.ready.first { $0.name == "Recipes" }!.fresh()
        let list = store.createList(name: "Recipes", kind: .ideas, addOns: ListAddOns(stages: stages), keepsDone: true)
        let soup = try XCTUnwrap(store.addEntry("Soup", to: list))
        store.setStage(soup, stages[1])
        XCTAssertFalse(try XCTUnwrap(store.entries.first).isDone)

        stages[1].look = .fold
        var addOns = list.features
        addOns.stages = stages
        store.setAddOns(addOns, of: list)
        XCTAssertTrue(try XCTUnwrap(store.entries.first).isDone)
    }
}
