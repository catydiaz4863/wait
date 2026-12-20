import XCTest
@testable import Wait

/// 44: dots on See with… Month, and the day card's line.
final class SeeMonthTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { TestClock.date(2026, 12, day, hour, minute) }
    private func busy(_ day: Int, _ from: Int, _ to: Int) -> FreeTime.Block {
        FreeTime.Block(start: at(day, from), end: at(day, to))
    }

    func testDotsGrowWithTimeTogether() {
        XCTAssertEqual(SeeWith.dots(freeMinutes: 0), 0)
        XCTAssertEqual(SeeWith.dots(freeMinutes: 30), 1)
        XCTAssertEqual(SeeWith.dots(freeMinutes: 119), 1)
        XCTAssertEqual(SeeWith.dots(freeMinutes: 120), 2)
        XCTAssertEqual(SeeWith.dots(freeMinutes: 300), 2)
        XCTAssertEqual(SeeWith.dots(freeMinutes: 301), 3)
    }

    func testFreeMinutesCountOnlyThatDay() {
        let day = at(10, 0)
        XCTAssertEqual(SeeWith.freeMinutes(busy: [busy(10, 9, 15)], day: day, now: now, calendar: calendar), 480)
        XCTAssertEqual(SeeWith.freeMinutes(busy: [busy(10, 8, 20)], day: day, now: now, calendar: calendar), 120)
        XCTAssertEqual(SeeWith.freeMinutes(busy: [busy(10, 8, 22)], day: day, now: now, calendar: calendar), 0)
        // Busy another day doesn't change this one.
        XCTAssertEqual(SeeWith.freeMinutes(busy: [busy(11, 8, 22)], day: day, now: now, calendar: calendar), 14 * 60)
    }

    func testFreeLineSaysBothOrEveryone() {
        XCTAssertEqual(SeeWith.freeLine(minutes: 180, friends: 1), "You’re both free 3 hours")
        XCTAssertEqual(SeeWith.freeLine(minutes: 60, friends: 1), "You’re both free 1 hour")
        XCTAssertEqual(SeeWith.freeLine(minutes: 90, friends: 2), "Everyone’s free 1.5 hours")
        XCTAssertEqual(SeeWith.freeLine(minutes: 45, friends: 3), "Everyone’s free 45 min")
    }
}
