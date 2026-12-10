import XCTest
@testable import Wait

/// Title cleanup, the home screen's split of today, and the month grid.
final class LayoutLogicTests: XCTestCase {
    private let calendar = TestClock.calendar

    // MARK: - Title cleanup

    func testCleansWhatITyped() {
        let cases: [(String, String)] = [
            ("i gotta wash the dishes in an hour from now", "Wash the dishes"),
            ("mañana tengo dentist a las 3", "Dentist"),
            ("remind me to call mom tonight", "Call mom"),
            ("gym a las 7 de la mañana", "Gym"),
            ("dinner tomorrow at 8", "Dinner"),
            ("ugh, i have to finish the essay in 2 hours", "Finish the essay"),
            ("Pay Priya back $40 this weekend", "Pay Priya back $40"),
            ("lavar los platos en media hora", "Lavar los platos"),
        ]
        for (typed, expected) in cases {
            XCTAssertEqual(TitleCleanup.clean(typed, removingTime: true), expected, typed)
        }
    }

    func testKeepsTimeWordsWhenTheyDidntSetTheTime() {
        XCTAssertEqual(
            TitleCleanup.clean("i need to call the landlord tomorrow", removingTime: false),
            "Call the landlord tomorrow")
    }

    func testNeverEmptiesATitle() {
        XCTAssertEqual(TitleCleanup.clean("tomorrow", removingTime: true), "Tomorrow")
    }

    // MARK: - Today on the home screen

    func testTodaySplitsIntoScheduleAndTodos() {
        var brunch = Item(title: "Brunch")
        brunch.kind = .plan
        brunch.timePrecision = .exact
        brunch.startAt = TestClock.date(2026, 12, 9, 11)
        var gym = Item.on(9, "Gym", precision: .partOfDay)
        gym.partOfDay = .evening
        let laundry = Item.on(9, "Laundry")
        var rent = Item.on(7, "Pay rent")
        rent.importance = .must  // missed: never carried into today (Home's Missed card has it)

        let agenda = Agenda.build(from: [laundry, gym, brunch, rent], now: TestClock.now, calendar: calendar)

        XCTAssertEqual(agenda.todaySchedule.map(\.title), ["Brunch", "Gym"])
        XCTAssertEqual(agenda.todayTodos.map(\.title), ["Laundry"])
    }

    func testUpcomingPlansGoBeyondTheWeek() {
        var recital = Item.on(12, "Ballet recital")
        recital.kind = .plan
        var meeting = Item(title: "Pole team meeting")
        meeting.kind = .plan
        meeting.timePrecision = .day
        meeting.startAt = TestClock.date(2027, 1, 8)
        let rent = Item.on(11, "Pay rent")

        let agenda = Agenda.build(from: [meeting, rent, recital], now: TestClock.now, calendar: calendar)

        XCTAssertEqual(agenda.upcomingPlans.map(\.title), ["Ballet recital", "Pole team meeting"])
        XCTAssertEqual(agenda.upcomingTodos.map(\.title), ["Pay rent"])
    }

    func testRelativeDay() {
        XCTAssertEqual(ItemFormat.relativeDay(TestClock.day(9), now: TestClock.now, calendar: calendar), "Today")
        XCTAssertEqual(ItemFormat.relativeDay(TestClock.day(10), now: TestClock.now, calendar: calendar), "Tomorrow")
        XCTAssertEqual(ItemFormat.relativeDay(TestClock.day(17), now: TestClock.now, calendar: calendar), "In 8 days")
    }

    // MARK: - Month grid

    func testDecember2026Grid() {
        let grid = MonthGrid(containing: TestClock.now, calendar: calendar)

        // Dec 1 2026 is a Tuesday; weeks start on Sunday here: two blanks first.
        XCTAssertEqual(grid.cells.prefix(2).filter { $0 == nil }.count, 2)
        XCTAssertEqual(grid.cells[2], TestClock.day(1))
        XCTAssertEqual(grid.days.count, 31)
        XCTAssertEqual(grid.shifted(by: 1, calendar: calendar).month, TestClock.date(2027, 1, 1))
        XCTAssertEqual(MonthGrid.weekdaySymbols(calendar: calendar).count, 7)
    }

    func testItemsLandOnEveryDayTheyCover() {
        var trip = Item(title: "Mexico")
        trip.timePrecision = .range
        trip.startAt = TestClock.day(20)
        trip.endAt = TestClock.day(22)
        var dropped = Item.on(20, "Dropped")
        dropped.status = .dropped
        let undated = Item(title: "Someday")
        var nextMonth = Item(title: "January")
        nextMonth.timePrecision = .day
        nextMonth.startAt = TestClock.date(2027, 1, 3)

        let grid = MonthGrid(containing: TestClock.now, calendar: calendar)
        let byDay = grid.itemsByDay([trip, dropped, undated, nextMonth], calendar: calendar)

        XCTAssertEqual(byDay.keys.sorted(), [TestClock.day(20), TestClock.day(21), TestClock.day(22)])
        XCTAssertEqual(byDay[TestClock.day(21)]?.map(\.title), ["Mexico"])
    }
}
