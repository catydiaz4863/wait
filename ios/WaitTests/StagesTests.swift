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

    func testSectionsAreFurthestAlongFirst() {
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
        XCTAssertEqual(sections.map(\.stage.name), ["Reading", "Want to read", "Read", "Didn't finish"])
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
}
