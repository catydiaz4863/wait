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
        XCTAssertEqual(test.items.filter { $0.sessionFor == nil }.count, 50)
        // An exam: on the calendar, with study sessions booked before it.
        let study = try XCTUnwrap(test.items.first { $0.title == "Bio: Study for Exam 2" })
        XCTAssertGreaterThan(Deadlines.progress(of: study, among: test.items).total, 0)
        XCTAssertNotNil(test.items.first { $0.title == "Bio: Exam 2" && $0.firmness == .locked })
        // Bio's two late quizzes: Home offers to give it more time.
        XCTAssertTrue(test.insights().contains { $0.title == "Bio tends to run long" })
        // School and work: a deadline with one session done and more booked ahead.
        let quiz = try XCTUnwrap(test.items.first { $0.title == "Bio: Ch. 12 quiz" })
        XCTAssertEqual(quiz.area, .school)
        XCTAssertEqual(Deadlines.progress(of: quiz, among: test.items).done, 1)
        XCTAssertGreaterThan(Deadlines.progress(of: quiz, among: test.items).total, 1)
        XCTAssertTrue(AreaFilter.offered(test.items))
        // Morning plans that offer a wake-up (tomorrow's 9 AM Biology, the 7 AM lab).
        XCTAssertTrue(test.items.contains { WakeUps.isCandidate($0, calendar: .current) })
        XCTAssertEqual(test.habits.map(\.name), ["Gym", "Water the plants", "Read"])
        XCTAssertEqual(Set(test.lists.map(\.name)),
                       ["Groceries", "Restaurants to try", "Packing for Miami", "Gift ideas", "Movies to watch"])
        XCTAssertEqual(test.memories.count, 9)
        // Places for suggestions: each has a kind; two loved, one only been.
        let places = test.entries.filter { $0.place != nil }
        XCTAssertEqual(places.count, 8)
        XCTAssertTrue(places.allSatisfy { !($0.place?.category ?? "").isEmpty })
        XCTAssertEqual(Set(places.filter { $0.lovedAt != nil }.map(\.text)), ["Marlowe's", "Blue Harbor"])
        XCTAssertEqual(places.filter { $0.isDone && $0.lovedAt == nil }.map(\.text), ["Taquería La Palma"])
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
        _ = real.remember("Maya is their sister")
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
