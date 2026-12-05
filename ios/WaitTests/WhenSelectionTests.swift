import XCTest
@testable import Wait

final class WhenSelectionTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testWeekendFromMidweekSaturdayAndSunday() {
        let fromWednesday = WhenSelection.weekend(from: TestClock.now, calendar: calendar)
        XCTAssertEqual(fromWednesday.0, TestClock.day(12))
        XCTAssertEqual(fromWednesday.1, TestClock.day(13))

        let fromSaturday = WhenSelection.weekend(from: TestClock.date(2026, 12, 12, 10), calendar: calendar)
        XCTAssertEqual(fromSaturday.0, TestClock.day(12))
        XCTAssertEqual(fromSaturday.1, TestClock.day(13))

        let fromSunday = WhenSelection.weekend(from: TestClock.date(2026, 12, 13, 10), calendar: calendar)
        XCTAssertEqual(fromSunday.0, TestClock.day(13))
        XCTAssertEqual(fromSunday.1, TestClock.day(13))
    }

    func testTonightIsThisEvening() {
        var item = Item(title: "Drinks")
        WhenSelection(kind: .tonight).apply(to: &item, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(item.timePrecision, .partOfDay)
        XCTAssertEqual(item.partOfDay, .evening)
        XCTAssertEqual(item.startAt, TestClock.day(9))
    }

    func testWeekendBecomesARange() {
        var item = Item(title: "Hang out")
        WhenSelection(kind: .weekend).apply(to: &item, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(item.timePrecision, .range)
        XCTAssertEqual(item.startAt, TestClock.day(12))
        XCTAssertEqual(item.endAt, TestClock.day(13))
    }

    func testNoDateClearsTime() {
        var item = Item.on(10)
        WhenSelection(kind: .none).apply(to: &item, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(item.timePrecision, .none)
        XCTAssertNil(item.startAt)
    }

    func testEditingRoundTripKeepsExactTimeAndRanges() {
        var lunch = Item(title: "Lunch")
        lunch.timePrecision = .exact
        lunch.startAt = TestClock.date(2026, 12, 11, 12, 30)

        var copy = lunch
        WhenSelection.from(lunch).apply(to: &copy, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(copy.timePrecision, .exact)
        XCTAssertEqual(copy.startAt, lunch.startAt)

        var trip = Item.on(20, "Trip", precision: .range)
        trip.endAt = TestClock.day(27)
        var tripCopy = trip
        WhenSelection.from(trip).apply(to: &tripCopy, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(tripCopy.timePrecision, .range)
        XCTAssertEqual(tripCopy.endAt, TestClock.day(27))
    }

    func testMovedToTomorrowKeepsTheKindOfTime() {
        var appointment = Item(title: "Doctor")
        appointment.timePrecision = .exact
        appointment.startAt = TestClock.date(2026, 12, 9, 11)
        let movedAppointment = appointment.movedToTomorrow(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(movedAppointment.startAt, TestClock.date(2026, 12, 10, 11))

        let undated = Item(title: "Call landlord")
        let movedUndated = undated.movedToTomorrow(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(movedUndated.timePrecision, .day)
        XCTAssertEqual(movedUndated.startAt, TestClock.day(10))

        var weekend = Item.on(5, "Weekend", precision: .range)
        weekend.endAt = TestClock.day(6)
        let movedWeekend = weekend.movedToTomorrow(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(movedWeekend.startAt, TestClock.day(10))
        XCTAssertEqual(movedWeekend.endAt, TestClock.day(11))
    }
}
