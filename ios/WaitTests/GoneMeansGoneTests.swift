import GRDB
import XCTest
@testable import Wait

/// Gone means gone (51): checked today, gone tomorrow; deletes erased a week later.
final class GoneMeansGoneTests: XCTestCase {
    private var store: ItemStore!

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty())
    }

    private func done(_ text: String, on list: ItemList, at: Date) throws {
        var entry = try XCTUnwrap(store.addEntry(text, to: list))
        entry.isDone = true
        entry.doneAt = at
        store.update(entry)
    }

    func testCheckedThingsLeaveTheNextDayUnlessTheListKeepsThem() throws {
        let now = Date()
        let yesterday = now.addingTimeInterval(-26 * 60 * 60)
        let groceries = store.createList(name: "Groceries", kind: .shopping, keepsDone: false)
        let movies = store.createList(name: "Movies", kind: .ideas, keepsDone: true)
        try done("Eggs", on: groceries, at: yesterday)
        try done("Milk", on: groceries, at: now)
        _ = store.addEntry("Bread", to: groceries)
        try done("Dune", on: movies, at: yesterday)

        XCTAssertEqual(store.leftoverDone(now: now).map(\.text), ["Eggs"])
        store.clearYesterdaysDone(now: now)
        XCTAssertEqual(Set(store.entries.map(\.text)), ["Milk", "Bread", "Dune"])
    }

    func testDeletesAreErasedAWeekLaterOnceBackedUp() throws {
        let list = store.createList(name: "Errands", kind: .general)
        let old = try XCTUnwrap(store.addEntry("Old", to: list))
        let recent = try XCTUnwrap(store.addEntry("Recent", to: list))
        store.delete(old)
        store.delete(recent)
        let later = Date().addingTimeInterval(8 * 24 * 60 * 60)
        func rows() throws -> [String] {
            try store.database.dbQueue.read { db in try String.fetchAll(db, sql: "SELECT text FROM listEntry ORDER BY text") }
        }

        // Signed in and not backed up yet: kept so other phones hear about it.
        store.personKey = "cat"
        store.eraseOldDeletes(now: later)
        XCTAssertEqual(try rows(), ["Old", "Recent"])

        // Backed up: the one deleted over a week ago goes.
        try store.database.dbQueue.write { db in
            try db.execute(sql: "UPDATE listEntry SET needsSync = 0")
            try db.execute(sql: "UPDATE listEntry SET deletedAt = ? WHERE text = 'Recent'", arguments: [later.addingTimeInterval(-60)])
        }
        store.eraseOldDeletes(now: later)
        XCTAssertEqual(try rows(), ["Recent"])
    }

    func testSignedOutThereIsNoBackupToWaitFor() throws {
        let list = store.createList(name: "Errands", kind: .general)
        let old = try XCTUnwrap(store.addEntry("Old", to: list))
        store.delete(old)
        store.personKey = "me"
        store.eraseOldDeletes(now: Date().addingTimeInterval(8 * 24 * 60 * 60))
        let count = try store.database.dbQueue.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM listEntry") }
        XCTAssertEqual(count, 0)
    }
}
