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
        item.nextCheckAt = TestClock.date(2026, 12, 10, 12, 30)
        item.resurfaceCount = 2
        store.add(item)

        let saved = store.items.first
        XCTAssertEqual(saved?.firmness, .locked)
        XCTAssertEqual(saved?.timePrecision, .range)
        XCTAssertEqual(saved?.endAt, TestClock.day(27))
        XCTAssertEqual(saved?.note, "passport!")
        XCTAssertEqual(saved?.nextCheckAt, TestClock.date(2026, 12, 10, 12, 30))
        XCTAssertEqual(saved?.resurfaceCount, 2)
    }

    func testLetNiceGoDropsOnlyTodaysNiceLeftovers() {
        let local = ItemStore(database: database, calendar: TestClock.calendar)
        var rent = Item.on(9, "Pay rent")
        rent.importance = .must
        local.add(rent)
        local.add(.on(9, "Closet"))
        local.add(.on(10, "Tomorrow thing"))

        local.letNiceGo(now: TestClock.now)

        let statuses = Dictionary(uniqueKeysWithValues: local.items.map { ($0.title, $0.status) })
        XCTAssertEqual(statuses["Pay rent"], .open)
        XCTAssertEqual(statuses["Closet"], .dropped)
        XCTAssertEqual(statuses["Tomorrow thing"], .open)
    }

    func testMaintenanceSavesAndLogs() throws {
        let local = ItemStore(database: database, calendar: TestClock.calendar)
        local.add(.on(7, "Go to the mall"))

        local.runMaintenance(now: TestClock.now)

        XCTAssertEqual(local.items.first?.timePrecision, TimePrecision.none)
        XCTAssertNotNil(local.items.first?.nextCheckAt)
        let kinds = try database.dbQueue.read { db in
            try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid").map(\.kind)
        }
        XCTAssertEqual(kinds, [.created, .rescheduled])
    }

    func testSnoozeMovesATimedToDoFifteenMinutesOut() {
        var dishes = Item(title: "Dishes")
        dishes.timePrecision = .exact
        dishes.startAt = TestClock.date(2026, 12, 9, 9, 45)
        store.add(dishes)

        store.snooze(store.items[0], now: TestClock.now)

        XCTAssertEqual(store.items[0].startAt, TestClock.date(2026, 12, 9, 10, 15))
        XCTAssertEqual(store.items[0].timePrecision, .exact)
    }

    func testDeleteRemovesItem() {
        store.add(Item(title: "Oops"))
        store.delete(store.items[0])
        XCTAssertTrue(store.items.isEmpty)
    }
}
