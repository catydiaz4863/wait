import XCTest
@testable import Wait

/// Habits, counted by the week. Now = Wed Dec 9 2026, 10:00 New York; weeks start on Sunday,
/// so this week is Dec 6–12 and last week was Nov 29 – Dec 5.
final class HabitsTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func key(_ month: Int, _ day: Int) -> String {
        Habits.dayKey(TestClock.date(2026, month, day), calendar: calendar)
    }

    private func habit(_ perWeek: Int, since: (Int, Int) = (11, 1)) -> Habit {
        var habit = Habit(name: "Gym", emoji: "🏋️", perWeek: perWeek)
        habit.createdAt = TestClock.date(2026, since.0, since.1, 9)
        return habit
    }

    private func progress(_ habit: Habit, _ days: [(Int, Int)]) -> Habits.Progress {
        Habits.progress(habit, days: Set(days.map { key($0.0, $0.1) }), now: now, calendar: calendar)
    }

    /// Gym 3× a week since Nov 1, on whatever days fit: 5 full weeks, 2 so far this week.
    private let gymDays: [(Int, Int)] = [
        (11, 2), (11, 4), (11, 7), (11, 9), (11, 10), (11, 11), (11, 15), (11, 20), (11, 21),
        (11, 23), (11, 24), (11, 28), (11, 29), (12, 1), (12, 5), (12, 6), (12, 8),
    ]

    func testDayKeys() {
        XCTAssertEqual(Habits.dayKey(now, calendar: calendar), "2026-12-09")
        XCTAssertEqual(Habits.date(fromKey: "2026-12-09", calendar: calendar), TestClock.day(9))
        XCTAssertNil(Habits.date(fromKey: "soon", calendar: calendar))
        XCTAssertEqual(Habits.daysThisWeek(now: now, calendar: calendar), [6, 7, 8, 9].map { TestClock.day($0) })
    }

    func testAnyThreeDaysAWeekIsOnTrack() {
        let result = progress(habit(3), gymDays)
        XCTAssertEqual(result.thisWeek, 2)
        XCTAssertEqual(result.target, 3)
        XCTAssertFalse(result.doneToday)
        XCTAssertEqual(result.allTime, 17)
        XCTAssertEqual(result.onTrackText, "On track 5 weeks in a row")
        XCTAssertEqual(result.strength, 0.7627, accuracy: 0.001)
        XCTAssertEqual(result.stage, .routine)
        XCTAssertEqual(result.message, "1 more this week, any day.")
    }

    func testAMissedWeekOnlyDipsALittle() {
        let missed = gymDays.filter { !($0.0 == 11 && (15...21).contains($0.1)) }
        let result = progress(habit(3), missed)
        XCTAssertEqual(result.stage, .routine)  // still part of my routine
        XCTAssertEqual(result.strength, 0.6609, accuracy: 0.001)
        XCTAssertEqual(result.onTrackText, "On track 4 of the last 5 weeks · 2 in a row")
        XCTAssertEqual(result.allTime, 14)  // never resets
    }

    func testThisWeekNeverCountsAgainstMe() {
        // Wednesday, nothing yet this week: strength is what the finished weeks earned.
        let finishedOnly = gymDays.filter { $0.0 == 11 || $0.1 <= 5 }
        let result = progress(habit(3), finishedOnly)
        XCTAssertEqual(result.strength, 0.7627, accuracy: 0.001)
        XCTAssertEqual(result.message, "New week. Any day counts.")
        XCTAssertEqual(result.onTrackText, "On track 5 weeks in a row")
    }

    func testGettingBetterIsNoticed() {
        // Watering the plants daily: 2, 3, 4, 5, then 6 days, and 4 so far this week.
        var days: [(Int, Int)] = []
        for (week, count) in [2, 3, 4, 5, 6].enumerated() {
            let start = calendar.date(byAdding: .day, value: 7 * week, to: TestClock.date(2026, 11, 1))!
            for offset in 0..<count {
                let day = calendar.dateComponents([.month, .day], from: calendar.date(byAdding: .day, value: offset, to: start)!)
                days.append((day.month!, day.day!))
            }
        }
        days += [(12, 6), (12, 7), (12, 8), (12, 9)]
        var plants = habit(7)
        plants.name = "Water the plants"
        let result = progress(plants, days)
        XCTAssertTrue(result.doneToday)
        XCTAssertEqual(result.stage, .gettingThere)
        XCTAssertEqual(result.strength, 0.5151, accuracy: 0.001)
        XCTAssertNil(result.onTrackText)  // never "0 weeks"
        XCTAssertEqual(result.allTime, 24)
    }

    func testStartingMidWeekIsFine() {
        // Started Friday with one day: that week doesn't count against me.
        let result = progress(habit(3, since: (12, 4)), [(12, 4)])
        XCTAssertEqual(result.stage, .starting)
        XCTAssertGreaterThan(result.strength, 0)
        XCTAssertNil(result.onTrackText)
        XCTAssertEqual(progress(habit(3, since: (12, 4)), [(12, 4), (12, 5), (12, 5)]).allTime, 2)
    }

    func testFutureDaysDontCount() {
        let result = progress(habit(3, since: (12, 6)), [(12, 6), (12, 11)])
        XCTAssertEqual(result.thisWeek, 1)
        XCTAssertEqual(result.allTime, 1)
    }

    func testStages() {
        XCTAssertEqual(Habits.Stage.of(0), .starting)
        XCTAssertEqual(Habits.Stage.of(0.25), .building)  // one good week
        XCTAssertEqual(Habits.Stage.of(0.5), .gettingThere)
        XCTAssertEqual(Habits.Stage.of(0.7), .routine)
        XCTAssertEqual(Habits.Stage.of(0.87), .habit)  // about 7 good weeks
    }

    func testMessagesAreAlwaysKind() {
        XCTAssertEqual(Habits.message(thisWeek: 3, target: 3, lastWeek: 1, best: 3),
                       "Done for this week. Anything more is a bonus.")
        XCTAssertEqual(Habits.message(thisWeek: 7, target: 7, lastWeek: 5, best: 6), "Every day this week 🌟")
        XCTAssertEqual(Habits.message(thisWeek: 5, target: 7, lastWeek: 3, best: 4), "Your best week yet.")
        XCTAssertEqual(Habits.message(thisWeek: 4, target: 7, lastWeek: 2, best: 6), "2 more days than last week.")
        XCTAssertEqual(Habits.message(thisWeek: 1, target: 3, lastWeek: 0, best: 0), "1 more day than last week.")
        XCTAssertEqual(Habits.message(thisWeek: 1, target: 3, lastWeek: 2, best: 3), "2 more this week, any days.")
        XCTAssertEqual(Habits.message(thisWeek: 0, target: 3, lastWeek: 3, best: 3), "New week. Any day counts.")
    }

    func testWinsAddUpAcrossHabits() {
        let gym = progress(habit(3), gymDays)  // 2 this week, 17 all time, 🌳
        let plants = progress(habit(1, since: (12, 6)), [(12, 7)])  // met this week
        let summary = Habits.summary([gym, plants])
        XCTAssertEqual(summary, Habits.Summary(thisWeek: 3, onTrack: 1, habits: 2, allTime: 18, routines: 1,
                                               madeHabits: 0))
        XCTAssertEqual(Habits.summary([]).allTime, 0)
        XCTAssertEqual(HabitsView.stagesLine(summary), "🌳 1 part of your routine")
        XCTAssertNil(HabitsView.stagesLine(Habits.summary([plants])))
    }

    func testRhythmLabels() {
        XCTAssertEqual(habit(1).rhythm, "Once a week")
        XCTAssertEqual(habit(3).rhythm, "3× a week")
        XCTAssertEqual(habit(7).rhythm, "Every day")
    }

    // MARK: - Store and sync

    func testCheckingInTogglesAndSyncs() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let gym = try XCTUnwrap(store.addHabit(name: "  Gym ", emoji: "🏋️", perWeek: 3))
        XCTAssertEqual(store.habits.map(\.name), ["Gym"])
        XCTAssertNil(store.addHabit(name: "   ", emoji: "✨", perWeek: 3))

        XCTAssertTrue(store.toggleCheck(gym, on: now, calendar: calendar))
        XCTAssertEqual(store.checkedDays(gym), ["2026-12-09"])
        XCTAssertFalse(store.toggleCheck(gym, on: now, calendar: calendar))  // tap again: undo
        XCTAssertTrue(store.checkedDays(gym).isEmpty)
        XCTAssertTrue(store.toggleCheck(gym, on: now, calendar: calendar))  // and back, same record
        XCTAssertEqual(store.habitChecks.count, 1)

        let pending = store.pendingChanges()
        XCTAssertEqual(pending.habits.map(\.id), [gym.id])
        XCTAssertEqual(pending.habitChecks.map(\.id), [HabitCheck.id(habitId: gym.id, day: "2026-12-09")])
        let json = try JSONSerialization.jsonObject(
            with: SyncWire.makeEncoder().encode(SyncWire.request(since: 0, pending: pending))) as? [String: Any]
        let kinds = (json?["records"] as? [[String: Any]])?.compactMap { $0["kind"] as? String }
        XCTAssertEqual(kinds, ["habit", "habitCheck"])

        store.markSynced(pending)
        XCTAssertTrue(store.pendingChanges().habitChecks.isEmpty)

        // The other phone undid it later.
        var undone = store.habitChecks[0]
        undone.deletedAt = now.addingTimeInterval(60)
        undone.updatedAt = Date().addingTimeInterval(60)
        XCTAssertTrue(store.applyRemote(items: [], events: [], habitChecks: [undone]))
        XCTAssertTrue(store.checkedDays(gym).isEmpty)

        store.deleteHabit(gym)
        XCTAssertTrue(store.habits.isEmpty)
    }
}
