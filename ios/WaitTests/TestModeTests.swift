import XCTest
@testable import Wait

/// Test mode's erase and sample data (on in-memory databases, never the real ones).
@MainActor
final class TestModeTests: XCTestCase {
    private func store(testing: Bool) throws -> ItemStore {
        let store = ItemStore(database: try AppDatabase.empty())
        if testing { store.swapDatabase(try AppDatabase.empty(), testing: true) }
        return store
    }

    func testSampleStuffOnlyGoesIntoTestMode() throws {
        let real = try store(testing: false)
        TestData.fill(real)
        XCTAssertTrue(real.items.isEmpty)

        let test = try store(testing: true)
        TestData.fill(test)
        XCTAssertEqual(test.items.count, 13)
        XCTAssertEqual(test.habits.map(\.name), ["Gym", "Water the plants", "Read"])
        XCTAssertEqual(test.lists.map(\.name), ["Groceries", "Restaurants to try"])
        XCTAssertEqual(test.memories.count, 2)
        let landlord = try XCTUnwrap(test.items.first { $0.title == "Call landlord" })
        XCTAssertEqual(test.moveCounts()[landlord.id], 2)  // the next move asks
        let gym = try XCTUnwrap(test.habits.first { $0.name == "Gym" })
        XCTAssertEqual(test.progress(gym).allTime, 15)
    }

    func testErasingTestDataDeletesItForGood() throws {
        let test = try store(testing: true)
        TestData.fill(test)
        test.eraseEverything()
        XCTAssertTrue(test.items.isEmpty)
        XCTAssertTrue(test.habits.isEmpty && test.lists.isEmpty && test.memories.isEmpty)
        XCTAssertFalse(test.hasPendingChanges)  // gone, not waiting to sync
    }

    func testStartingFreshAlsoClearsTheBackup() throws {
        let real = try store(testing: false)
        real.add(Item(title: "Old test thing"))
        let gym = try XCTUnwrap(real.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3))
        real.toggleCheck(gym, on: Date())
        _ = real.createList(name: "Groceries")
        _ = real.remember("Ana is their sister")
        real.markSynced(real.pendingChanges())

        real.eraseEverything()
        XCTAssertTrue(real.items.isEmpty && real.habits.isEmpty && real.habitChecks.isEmpty)
        XCTAssertTrue(real.lists.isEmpty && real.memories.isEmpty)
        // The deletions go up with the next sync, so the backup doesn't bring them back.
        let pending = real.pendingChanges()
        XCTAssertEqual(pending.items.count, 1)
        XCTAssertNotNil(pending.items.first?.deletedAt)
        XCTAssertEqual(pending.habits.count + pending.habitChecks.count + pending.lists.count + pending.memories.count, 4)
    }
}
