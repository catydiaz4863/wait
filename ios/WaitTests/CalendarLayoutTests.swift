import XCTest
@testable import Wait

/// Week / 3-Day timelines and the Agenda. Now = Wed Dec 9 2026, 10:00 New York.
final class CalendarLayoutTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func timed(_ title: String, day: Int = 9, _ from: (Int, Int), _ to: (Int, Int)? = nil,
                       kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, from.0, from.1)
        item.endAt = to.map { TestClock.date(2026, 12, day, $0.0, $0.1) }
        return item
    }

    func testTimedAndAllDaySplit() {
        var picnic = Item.on(9, "Picnic")
        picnic.kind = .plan
        let items = [timed("Dentist", (15, 0), (16, 0)), .on(9, "Laundry"), picnic, timed("Tomorrow thing", day: 10, (9, 0))]
        let day = CalendarLayout.layout(items, on: TestClock.day(9), calendar: calendar)
        let dentist = day.blocks.first { $0.item.title == "Dentist" }
        XCTAssertEqual(dentist?.start, 15 * 60)
        XCTAssertEqual(dentist?.end, 16 * 60)
        XCTAssertNil(dentist?.softLabel)
        // A to-do with a day and no time sits at the top of the day, not at 9 AM.
        XCTAssertEqual(day.allDay.map(\.title), ["Laundry"])
        XCTAssertNil(day.blocks.first { $0.item.title == "Laundry" })
        // A plan with no time still goes in the day.
        let plan = day.blocks.first { $0.item.title == "Picnic" }
        XCTAssertEqual(plan?.start, 9 * 60)
        XCTAssertEqual(plan?.softLabel, "No time yet")
    }

    func testPartOfDayAndTripsPlacement() {
        var recital = Item.on(12, "Ballet recital", precision: .partOfDay)
        recital.kind = .plan
        recital.partOfDay = .afternoon
        var trip = Item.on(12, "Miami", precision: .range)
        trip.kind = .plan
        trip.endAt = TestClock.day(14)
        let day = CalendarLayout.layout([recital, trip], on: TestClock.day(12), calendar: calendar)
        XCTAssertEqual(day.allDay.map(\.title), ["Miami"])
        XCTAssertEqual(day.blocks.first?.start, 12 * 60)
        XCTAssertEqual(day.blocks.first?.softLabel, "Afternoon")
    }

    func testDefaultLengthsAndMinimumHeight() {
        let plan = timed("Call", (9, 0))
        let todo = timed("Dishes", (20, 0), kind: .task)
        let blocks = CalendarLayout.layout([plan, todo], on: TestClock.day(9), calendar: calendar).blocks
        XCTAssertEqual(blocks.first { $0.item.title == "Call" }?.end, 10 * 60)  // plans: an hour
        XCTAssertEqual(blocks.first { $0.item.title == "Dishes" }?.end, 20 * 60 + 30)  // to-dos: 30 min
    }

    func testOverlapsShareTheWidth() {
        let blocks = CalendarLayout.layout([
            timed("A", (9, 0), (11, 0)),
            timed("B", (10, 0), (12, 0)),
            timed("C", (11, 0), (11, 30)),
            timed("D", (13, 0), (14, 0)),
        ], on: TestClock.day(9), calendar: calendar).blocks
        func block(_ title: String) -> CalendarLayout.Block? { blocks.first { $0.item.title == title } }

        XCTAssertEqual(block("A")?.column, 0)
        XCTAssertEqual(block("B")?.column, 1)
        XCTAssertEqual(block("C")?.column, 0)  // A ended at 11: C takes its column
        XCTAssertEqual(block("A")?.columns, 2)
        XCTAssertEqual(block("C")?.columns, 2)
        XCTAssertEqual(block("D")?.column, 0)
        XCTAssertEqual(block("D")?.columns, 1)  // on its own
    }

    func testLateNightIsClippedToTheDay() {
        let party = timed("Party", (22, 0), (23, 59))
        var late = party
        late.endAt = TestClock.date(2026, 12, 10, 2)
        let block = CalendarLayout.layout([late], on: TestClock.day(9), calendar: calendar).blocks.first
        XCTAssertEqual(block?.end, 24 * 60)
    }

    func testWeekStartsOnTheCalendarsFirstDay() {
        // en_US: weeks start on Sunday. Wed Dec 9 → Sun Dec 6.
        XCTAssertEqual(CalendarLayout.weekStart(for: TestClock.now, calendar: calendar), TestClock.day(6))
        XCTAssertEqual(CalendarLayout.days(from: TestClock.now, count: 3, calendar: calendar),
                       [TestClock.day(9), TestClock.day(10), TestClock.day(11)])
    }

    func testAgendaSkipsEmptyDaysAndSpansRanges() {
        var trip = Item.on(12, "Miami", precision: .range)
        trip.kind = .plan
        trip.endAt = TestClock.day(13)
        var dropped = Item.on(10, "Nope")
        dropped.status = .dropped
        let agenda = CalendarLayout.agenda(
            [trip, dropped, .on(9, "Laundry"), .on(1, "Old")], from: TestClock.now, days: 30, calendar: calendar)
        XCTAssertEqual(agenda.map(\.day), [TestClock.day(9), TestClock.day(12), TestClock.day(13)])
        XCTAssertEqual(agenda.last?.items.map(\.title), ["Miami"])
    }
}

final class MyHoursTests: XCTestCase {
    func testFromWorkHours() {
        var work = Schedule(name: "Work")
        work.week = [.init(weekday: 2, start: 9 * 60, end: 17 * 60), .init(weekday: 3, start: 8 * 60 + 30, end: 16 * 60)]
        XCTAssertEqual(MyHours.from([work]), MyHours(start: 8, end: 17))
    }

    func testNineToFiveWithNoHours() {
        XCTAssertEqual(MyHours.from([]), .standard)
    }

    func testOvernightShiftsDontFillTheDay() {
        var nights = Schedule(name: "Hospital")
        nights.week = [.init(weekday: 6, start: 19 * 60, end: 7 * 60)]
        XCTAssertEqual(MyHours.from([nights]), .standard)
        var days = Schedule(name: "Hospital")
        days.kind = .rotation
        days.rotation = .init(startDay: "2026-12-01", start: 7 * 60, end: 19 * 60)
        XCTAssertEqual(MyHours.from([days]), MyHours(start: 7, end: 19))
    }

    func testAlwaysAtLeastThreeHoursInsideTheDay() {
        XCTAssertEqual(MyHours.clamped(start: 10, end: 11), MyHours(start: 10, end: 13))
        XCTAssertEqual(MyHours.clamped(start: 23, end: 24), MyHours(start: 21, end: 24))
        XCTAssertEqual(MyHours.clamped(start: -2, end: 30), MyHours(start: 0, end: 24))
    }

    func testHourHeight() {
        XCTAssertEqual(MyHours.standard.hourHeight(fitting: 800), 100)
    }
}
