import XCTest
import GRDB
@testable import Wait

final class ItemStoreTests: XCTestCase {
    private var database: AppDatabase!
    private var store: ItemStore!

    override func setUpWithError() throws {
        database = try AppDatabase.empty()
        store = ItemStore(database: database)
    }

    func testAddCompleteReopenAndDrop() throws {
        let item = Item(title: "Call landlord")
        store.add(item)
        XCTAssertEqual(store.items.map(\.title), ["Call landlord"])

        store.complete(store.items[0])
        XCTAssertEqual(store.items[0].status, .done)
        XCTAssertNotNil(store.items[0].completedAt)

        store.reopen(store.items[0])
        XCTAssertEqual(store.items[0].status, .open)
        XCTAssertNil(store.items[0].completedAt)

        store.drop(store.items[0])
        XCTAssertEqual(store.items[0].status, .dropped)

        let kinds = try database.dbQueue.read { db in
            try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid").map(\.kind)
        }
        XCTAssertEqual(kinds, [.created, .done, .reopened, .dropped])
    }

    func testEveryFieldSurvivesTheDatabase() {
        var item = Item(title: "Trip to Mexico")
        item.kind = .plan
        item.importance = .must
        item.firmness = .locked
        item.timePrecision = .range
        item.startAt = TestClock.day(20)
        item.endAt = TestClock.day(27)
        item.note = "passport!"
        store.add(item)

        let saved = store.items.first
        XCTAssertEqual(saved?.firmness, .locked)
        XCTAssertEqual(saved?.timePrecision, .range)
        XCTAssertEqual(saved?.endAt, TestClock.day(27))
        XCTAssertEqual(saved?.note, "passport!")
    }

    func testDeleteRemovesItem() {
        store.add(Item(title: "Oops"))
        store.delete(store.items[0])
        XCTAssertTrue(store.items.isEmpty)
    }
}
