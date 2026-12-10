import XCTest
@testable import Wait

/// Habit details: usual times (remembered, only on the calendar if I ask), habits made
/// from the chat, and finishing a session logging the habit. Now = Wed Dec 9 2026, 10:00.
final class HabitTimesTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func gym(onCalendar: Bool?) -> Habit {
        var habit = Habit(name: "Gym", emoji: "🏋️", perWeek: 3)
        habit.id = "gym"
        habit.usualStart = 18 * 60
        habit.usualEnd = 19 * 60
        habit.usualDays = [2, 4, 6]  // Mon, Wed, Fri
        habit.usualPlace = "Planet Fitness"
        habit.onCalendar = onCalendar
        return habit
    }

    func testSummary() {
        XCTAssertEqual(Habits.usualSummary(gym(onCalendar: nil)), "Mon, Wed, Fri 6 PM – 7 PM · Planet Fitness")
        XCTAssertEqual(Habits.usualSummary(Habit(name: "Read")), "")
    }

    func testUsualTimesOnlyWhenShownOnCalendar() {
        let from = TestClock.day(7), to = TestClock.day(14)
        XCTAssertTrue(Habits.usualTimes([gym(onCalendar: nil)], from: from, to: to, calendar: calendar).isEmpty)
        XCTAssertTrue(Habits.usualTimes([gym(onCalendar: false)], from: from, to: to, calendar: calendar).isEmpty)
        let shown = Habits.usualTimes([gym(onCalendar: true)], from: from, to: to, calendar: calendar)
        XCTAssertEqual(shown.map(\.start), [7, 9, 11].map { TestClock.date(2026, 12, $0, 18) })
        XCTAssertEqual(Habits.busyItems([gym(onCalendar: true)], from: from, to: to, calendar: calendar).count, 3)
    }

    func testFinishedPlanFindsItsHabit() {
        let habits = [Habit(name: "Gym"), Habit(name: "Water the plants"), Habit(name: "Go")]
        XCTAssertEqual(Habits.habit(for: "Gym with Sam", in: habits)?.name, "Gym")
        XCTAssertEqual(Habits.habit(for: "go to the gym", in: habits)?.name, "Gym")
        XCTAssertEqual(Habits.habit(for: "Water the plants 🌱", in: habits)?.name, "Water the plants")
        XCTAssertNil(Habits.habit(for: "Gymnastics class", in: habits))
        XCTAssertNil(Habits.habit(for: "Go shopping", in: habits))  // too short to match
    }

    func testCompletingASessionLogsTheHabit() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let gym = try XCTUnwrap(store.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3))
        store.add(Item(title: "Gym"))
        store.complete(try XCTUnwrap(store.items.first))
        XCTAssertEqual(store.checkedDays(gym).count, 1)
    }

    private func wire(
        _ type: HabitActionWire.Kind, ref: String = "", name: String = "", emoji: String = "", perWeek: Int = 0,
        place: String = "", time: String = "", days: [String]? = nil, calendar: String = ""
    ) -> HabitActionWire {
        HabitActionWire(type: type, habitRef: ref, name: name, emoji: emoji, perWeek: perWeek,
                        place: place, time: time, days: days, calendar: calendar)
    }

    func testChatMakesAndChangesHabits() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let gym = try XCTUnwrap(store.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3))
        let context = HabitContext.build(habits: store.habits, checks: [], now: now, calendar: calendar)
        let edits = CaptureMapper.habitEdits([
            wire(.create, name: "Read", emoji: "📚", perWeek: 4),
            wire(.create, name: "read"),  // twice
            wire(.update, ref: "h1", place: "Planet Fitness", time: "18:00-19:00", days: ["mon", "wed"], calendar: "yes"),
            wire(.update, ref: "h9", perWeek: 2),  // no such habit
        ], context: context, now: now)
        XCTAssertEqual(edits.count, 2)
        XCTAssertEqual(CaptureMapper.habitEditLine(edits[0]), "New habit: 📚 Read, 4× a week")
        XCTAssertEqual(CaptureMapper.habitEditLine(edits[1]),
                       "🏋️ Gym: usually Mon, Wed 6 PM – 7 PM · Planet Fitness (on your calendar)")

        let result = CaptureResult(created: [], changes: [], summary: nil, question: nil, habitEdits: edits)
        XCTAssertFalse(result.isEmpty)
        store.applyCapture(result)
        XCTAssertEqual(store.habits.count, 2)
        XCTAssertEqual(store.habits.first { $0.id == gym.id }?.usualDays, [2, 4])
        store.undoCapture(result)
        XCTAssertEqual(store.habits.map(\.name), ["Gym"])
        XCTAssertNil(store.habits.first?.usualStart)
    }

    func testChatClearsTimes() {
        let context = HabitContext.build(habits: [gym(onCalendar: true)], checks: [], now: now, calendar: calendar)
        XCTAssertEqual(context.wire.first?.usual, "Mon, Wed, Fri 6 PM – 7 PM · Planet Fitness")
        let edits = CaptureMapper.habitEdits([wire(.update, ref: "h1", time: "off", days: [])], context: context, now: now)
        XCTAssertNil(edits.first?.after.usualStart)
        XCTAssertNil(edits.first?.after.usualDays)
    }
}
