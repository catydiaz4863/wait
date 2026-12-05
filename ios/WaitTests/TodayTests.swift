import XCTest
@testable import Wait

/// The top of Home. Now = Wed Dec 9 2026, 10:00 New York.
final class TodayTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func at(_ title: String, _ hour: Int, _ minute: Int = 0, day: Int = 9, kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, hour, minute)
        return item
    }

    func testGreeting() {
        XCTAssertEqual(Today.greeting(at: TestClock.date(2026, 12, 9, 7), calendar: calendar), "Good morning")
        XCTAssertEqual(Today.greeting(at: TestClock.date(2026, 12, 9, 13), calendar: calendar), "Good afternoon")
        XCTAssertEqual(Today.greeting(at: TestClock.date(2026, 12, 9, 19), calendar: calendar), "Good evening")
        XCTAssertEqual(Today.greeting(at: TestClock.date(2026, 12, 9, 1), calendar: calendar), "Hey, night owl")
    }

    func testSummaryAndProgress() {
        var done = at("Gym", 7, kind: .task)
        done.status = .done
        done.completedAt = TestClock.date(2026, 12, 9, 8)
        let items = [at("Dentist", 15), at("Dinner", 19), .on(9, "Laundry"), done]
        let agenda = Agenda.build(from: items, now: now, calendar: calendar)

        XCTAssertEqual(Today.summary(agenda), "2 plans and 1 thing to do")
        XCTAssertEqual(Today.progress(agenda), Today.Progress(done: 1, total: 4))
        XCTAssertEqual(Today.progress(agenda)?.label, "1 of 4 done")

        let empty = Agenda.build(from: [], now: now, calendar: calendar)
        XCTAssertEqual(Today.summary(empty), "Nothing on today")
        XCTAssertNil(Today.progress(empty))
    }

    func testNowLineSitsBetweenPastAndFuture() {
        let schedule = [at("Coffee", 8), at("Standup", 9, 45), at("Dentist", 15)]
        let rows = Today.timeline(schedule, now: now, calendar: calendar)
        XCTAssertEqual(rows.map(\.id), [schedule[0].id, schedule[1].id, "now", schedule[2].id])
        XCTAssertEqual(rows.first, .item(schedule[0], past: true))
        XCTAssertEqual(rows[1], .item(schedule[1], past: false))  // 9:45 plan still going until 10:45
    }

    func testNowLineAtTheEndWhenEverythingIsOver() {
        let rows = Today.timeline([at("Coffee", 8)], now: now, calendar: calendar)
        XCTAssertEqual(rows.last, .now)
        XCTAssertTrue(Today.timeline([], now: now, calendar: calendar).isEmpty)
    }

    func testUpNextAndCountdown() {
        let items = [at("Coffee", 8), at("Dentist", 15), at("Lunch", 12, 30), at("Tomorrow", 9, day: 10)]
        XCTAssertEqual(Today.next(items, now: now)?.title, "Lunch")
        XCTAssertNil(Today.next([at("Tomorrow late", 23, day: 10)], now: now))  // more than 12 hours away

        XCTAssertEqual(Today.countdown(to: TestClock.date(2026, 12, 9, 10, 25), now: now), "in 25 min")
        XCTAssertEqual(Today.countdown(to: TestClock.date(2026, 12, 9, 12, 10), now: now), "in 2 h 10 min")
        XCTAssertEqual(Today.countdown(to: TestClock.date(2026, 12, 9, 11), now: now), "in 1 h")
        XCTAssertTrue(Today.countdown(to: TestClock.date(2026, 12, 9, 15), now: now).hasPrefix("at "))
    }
}
