import XCTest
@testable import Wait

/// From Ale's feedback: notes on a habit (the steps of "Morning routine") and
/// dragging habits into my own order.
final class HabitNotesOrderTests: XCTestCase {
    private func store() throws -> ItemStore {
        ItemStore(database: try AppDatabase.empty(), calendar: TestClock.calendar)
    }

    func testNotesAreSavedTrimmedAndCleared() throws {
        let store = try store()
        var habit = try XCTUnwrap(store.addHabit(name: "Morning routine", emoji: "☀️", perWeek: 7))
        habit.notes = "  Make the bed\nStretch\n\n"
        store.update(habit)
        XCTAssertEqual(store.habits.first?.notes, "Make the bed\nStretch")

        habit = try XCTUnwrap(store.habits.first)
        habit.notes = "   \n "
        store.update(habit)
        XCTAssertNil(store.habits.first?.notes)
    }

    func testNotesShowAsSteps() {
        var habit = Habit(name: "Morning routine")
        XCTAssertNil(HabitDetailView.noteLines(habit))
        habit.notes = "- Make the bed\n\n• Stretch 5 min\n  Water  "
        XCTAssertEqual(HabitDetailView.noteLines(habit), ["Make the bed", "Stretch 5 min", "Water"])
        habit.notes = "Bring the blue mat"
        XCTAssertEqual(HabitDetailView.noteLines(habit), ["Bring the blue mat"])
    }

    func testDraggingSetsTheOrderAndItSticks() throws {
        let store = try store()
        for name in ["Gym", "Read", "Stretch"] {
            store.addHabit(name: name, emoji: "✨", perWeek: 3)
        }
        XCTAssertEqual(store.habits.map(\.name), ["Gym", "Read", "Stretch"])

        // Stretch to the top.
        store.moveHabits(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(store.habits.map(\.name), ["Stretch", "Gym", "Read"])

        store.reload()
        XCTAssertEqual(store.habits.map(\.name), ["Stretch", "Gym", "Read"])

        // A new one goes at the end.
        store.addHabit(name: "Walk", emoji: "🚶", perWeek: 5)
        XCTAssertEqual(store.habits.map(\.name), ["Stretch", "Gym", "Read", "Walk"])
    }

    func testOrderWithoutPositionsIsOldestFirst() {
        var a = Habit(name: "A"), b = Habit(name: "B"), c = Habit(name: "C")
        a.createdAt = Date(timeIntervalSince1970: 1)
        b.createdAt = Date(timeIntervalSince1970: 2)
        c.createdAt = Date(timeIntervalSince1970: 3)
        XCTAssertEqual([c, a, b].sorted(by: Habit.inOrder).map(\.name), ["A", "B", "C"])
        c.position = 0
        XCTAssertEqual([c, a, b].sorted(by: Habit.inOrder).map(\.name), ["C", "A", "B"])
    }
}
