import XCTest
@testable import Wait

final class CalendarDragTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func dentist() -> Item {
        var item = Item(title: "Dentist")
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, 15, 10, 30)
        item.endAt = TestClock.date(2026, 12, 15, 12)
        return item
    }

    func testSnapsToFifteenMinutes() {
        XCTAssertEqual(CalendarDrag.snapped(7), 0)
        XCTAssertEqual(CalendarDrag.snapped(8), 15)
        XCTAssertEqual(CalendarDrag.snapped(-22), -15)
        XCTAssertEqual(CalendarDrag.snapped(239), 240)
        XCTAssertEqual(CalendarDrag.days(130, columnWidth: 100), 1)
        XCTAssertEqual(CalendarDrag.days(-40, columnWidth: 100), 0)
    }

    func testMoveKeepsTheLength() {
        // Tue 10:30–12 to Wed 2:30 PM.
        let moved = CalendarDrag.moved(dentist(), day: TestClock.date(2026, 12, 15), blockStart: 630, blockEnd: 720,
                                       days: 1, minutes: 240, calendar: calendar)
        XCTAssertEqual(moved.startAt, TestClock.date(2026, 12, 16, 14, 30))
        XCTAssertEqual(moved.endAt, TestClock.date(2026, 12, 16, 16))
    }

    func testMoveStaysInsideTheDay() {
        let moved = CalendarDrag.moved(dentist(), day: TestClock.date(2026, 12, 15), blockStart: 630, blockEnd: 720,
                                       days: 0, minutes: 900, calendar: calendar)
        XCTAssertEqual(moved.startAt, TestClock.date(2026, 12, 15, 22, 30))
        let early = CalendarDrag.moved(dentist(), day: TestClock.date(2026, 12, 15), blockStart: 630, blockEnd: 720,
                                       days: 0, minutes: -900, calendar: calendar)
        XCTAssertEqual(early.startAt, TestClock.date(2026, 12, 15))
    }

    func testMovingOneWithoutATimeGivesItOne() {
        var errand = Item(title: "Errands")
        errand.timePrecision = .partOfDay
        errand.partOfDay = .evening
        errand.startAt = TestClock.date(2026, 12, 15)
        let moved = CalendarDrag.moved(errand, day: TestClock.date(2026, 12, 15), blockStart: 18 * 60,
                                       blockEnd: 19 * 60, days: 0, minutes: 60, calendar: calendar)
        XCTAssertEqual(moved.timePrecision, .exact)
        XCTAssertNil(moved.partOfDay)
        XCTAssertEqual(moved.startAt, TestClock.date(2026, 12, 15, 19))
        XCTAssertNil(moved.endAt)
    }

    func testDueDateMovesWithIt() {
        var item = dentist()
        item.dueAt = TestClock.date(2026, 12, 15, 23, 59)
        let moved = CalendarDrag.moved(item, day: TestClock.date(2026, 12, 15), blockStart: 630, blockEnd: 720,
                                       days: 1, minutes: 0, calendar: calendar)
        XCTAssertEqual(moved.dueAt, TestClock.date(2026, 12, 16, 23, 59))
    }

    func testResizeEitherEdgeAtLeastFifteenMinutes() {
        let day = TestClock.date(2026, 12, 15)
        let longer = CalendarDrag.resized(dentist(), edge: .end, blockStart: 630, blockEnd: 720, minutes: 90,
                                          day: day, calendar: calendar)
        XCTAssertEqual(longer.endAt, TestClock.date(2026, 12, 15, 13, 30))
        XCTAssertEqual(longer.startAt, TestClock.date(2026, 12, 15, 10, 30))
        let earlier = CalendarDrag.resized(dentist(), edge: .start, blockStart: 630, blockEnd: 720, minutes: -30,
                                           day: day, calendar: calendar)
        XCTAssertEqual(earlier.startAt, TestClock.date(2026, 12, 15, 10))
        let squashed = CalendarDrag.resized(dentist(), edge: .end, blockStart: 630, blockEnd: 720, minutes: -300,
                                            day: day, calendar: calendar)
        XCTAssertEqual(squashed.endAt, TestClock.date(2026, 12, 15, 10, 45))
    }

    func testDrawnStretch() {
        XCTAssertEqual(CalendarDrag.drawn(from: 905, to: 962).start, 900)
        XCTAssertEqual(CalendarDrag.drawn(from: 905, to: 962).end, 960)
        // Dragged upward: still in order.
        XCTAssertEqual(CalendarDrag.drawn(from: 962, to: 905).start, 900)
        // Just held: an hour.
        XCTAssertEqual(CalendarDrag.drawn(from: 600, to: 602).end, 660)
    }

    func testAllOfThemMovesTheWeekdays() {
        var club = dentist()
        club.repeatRule = RepeatRule(unit: .week, weekdays: [3, 7], until: TestClock.date(2027, 3, 1))
        let moved = CalendarDrag.movedSeries(club, day: TestClock.date(2026, 12, 15), blockStart: 630,
                                             blockEnd: 720, days: 1, minutes: 0, calendar: calendar)
        XCTAssertEqual(moved.repeatRule?.weekdays, [1, 4])  // Tue & Sat → Wed & Sun
        XCTAssertEqual(moved.repeatRule?.until, TestClock.date(2027, 3, 2))
    }

    func testJustThisOneSplitsOffAndTheSeriesGoesOn() {
        var club = dentist()
        club.repeatRule = RepeatRule(unit: .week)
        let (single, series) = CalendarDrag.detached(club, day: TestClock.date(2026, 12, 15), blockStart: 630,
                                                     blockEnd: 720, days: 1, minutes: 0, now: TestClock.now,
                                                     calendar: calendar)
        XCTAssertNotEqual(single.id, club.id)
        XCTAssertNil(single.repeatRule)
        XCTAssertEqual(single.startAt, TestClock.date(2026, 12, 16, 10, 30))
        XCTAssertEqual(series?.id, club.id)
        XCTAssertEqual(series?.startAt, TestClock.date(2026, 12, 22, 10, 30))
        XCTAssertEqual(series?.endAt, TestClock.date(2026, 12, 22, 12))
    }
}
