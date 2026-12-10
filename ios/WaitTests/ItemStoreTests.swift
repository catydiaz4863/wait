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
        item.location = "Cancún"
        item.people = ["Maya", "Leo"]
        store.add(item)

        let saved = store.items.first
        XCTAssertEqual(saved?.firmness, .locked)
        XCTAssertEqual(saved?.timePrecision, .range)
        XCTAssertEqual(saved?.endAt, TestClock.day(27))
        XCTAssertEqual(saved?.note, "passport!")
        XCTAssertEqual(saved?.nextCheckAt, TestClock.date(2026, 12, 10, 12, 30))
        XCTAssertEqual(saved?.resurfaceCount, 2)
        XCTAssertEqual(saved?.location, "Cancún")
        XCTAssertEqual(saved?.people, ["Maya", "Leo"])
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
        let mall = Item.on(7, "Go to the mall")
        var rent = Item.on(1, "Pay rent")
        rent.importance = .must
        rent.repeatRule = RepeatRule(unit: .month)
        local.add(mall)
        local.add(rent)

        local.runMaintenance(now: TestClock.now)

        // A missed day stays as it was: on its day, not done, nothing logged.
        let keptMall = local.items.first { $0.id == mall.id }
        XCTAssertEqual(keptMall?.timePrecision, .day)
        XCTAssertNil(keptMall?.nextCheckAt)
        // A repeating must that was let go moves on to the next one, and that's saved and logged.
        XCTAssertEqual(local.items.first { $0.id == rent.id }?.startAt, TestClock.date(2027, 1, 1))
        let kinds = try database.dbQueue.read { db in
            try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid").map(\.kind)
        }
        XCTAssertEqual(kinds, [.created, .created, .rescheduled])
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

    func testCaptureAppliesAndUndoesExactly() throws {
        var brunch = Item(title: "Brunch")
        brunch.kind = .plan
        brunch.timePrecision = .day
        brunch.startAt = TestClock.day(12)
        let landlord = Item(title: "Call the landlord")
        store.add([brunch, landlord])
        brunch = store.items.first { $0.id == brunch.id }!
        let landlordSaved = store.items.first { $0.id == landlord.id }!

        var moved = brunch
        moved.startAt = TestClock.day(13)
        var called = landlordSaved
        called.status = .done
        called.completedAt = Date()
        let result = CaptureResult(
            created: [Item(title: "Buy candles")],
            changes: [
                CaptureChange(kind: .rescheduled, before: brunch, after: moved),
                CaptureChange(kind: .completed, before: landlordSaved, after: called),
            ],
            summary: nil, question: nil)

        store.applyCapture(result)
        XCTAssertEqual(store.items.count, 3)
        XCTAssertEqual(store.items.first { $0.id == brunch.id }?.startAt, TestClock.day(13))
        XCTAssertEqual(store.items.first { $0.id == landlord.id }?.status, .done)

        store.undoCapture(result)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first { $0.id == brunch.id }?.startAt, TestClock.day(12))
        XCTAssertEqual(store.items.first { $0.id == landlord.id }?.status, .open)
        XCTAssertNil(store.items.first { $0.id == landlord.id }?.completedAt)

        let events = try database.dbQueue.read { db in
            try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid")
        }
        XCTAssertEqual(events.suffix(6).map(\.kind), [.created, .rescheduled, .done, .deleted, .edited, .edited])
        XCTAssertEqual(events.suffix(6).map(\.detail), ["ai", "ai", "ai", "undo", "undo", "undo"])
    }

    func testPrivateFlagSurvivesTheDatabase() {
        var item = Item(title: "Therapy")
        item.keepPrivate = true
        store.add(item)
        XCTAssertEqual(store.items.first?.keepPrivate, true)
    }
}
