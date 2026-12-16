import XCTest
@testable import Wait

/// Your wrap: the numbers and the vibe.
final class WrapTests: XCTestCase {
    private let calendar = TestClock.calendar
    private var now: Date { TestClock.date(2026, 12, 13, 20) }  // Sun Dec 13, 8 PM
    private var week: Wrap.Period { Wrap.lastWeek(before: now, calendar: calendar) }

    private func at(_ day: Int, _ hour: Int = 12) -> Date { TestClock.date(2026, 12, day, hour) }

    private func done(_ title: String, day: Int, hour: Int = 12, area: Item.Area? = nil) -> Item {
        var item = Item(title: title)
        item.status = .done
        item.completedAt = at(day, hour)
        item.area = area
        return item
    }

    private func plan(_ title: String, day: Int, with people: [String] = [], at place: String? = nil) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = at(day, 19)
        item.people = people
        item.location = place
        return item
    }

    func testOnSundayNightItsThisWeek() {
        XCTAssertEqual(week, .week(start: TestClock.day(7)))
        XCTAssertEqual(week.label(calendar: calendar), "Dec 7 – 13")
        XCTAssertEqual(Wrap.lastWeek(before: at(14), calendar: calendar), .week(start: TestClock.day(7)), "Monday: last week")
    }

    func testSocialButterfly() {
        let items = [plan("Dinner", day: 8, with: ["Angel"], at: "Casa Mono"),
                     plan("Drinks", day: 10, with: ["Angel"], at: "Casa Mono"),
                     plan("Movie", day: 11, with: ["Jenny"]),
                     done("Laundry", day: 9)]
        let result = Wrap.result(week, items: items, now: now, calendar: calendar)
        XCTAssertEqual(result.vibe, .social)
        XCTAssertEqual(result.stats.topPerson?.name, "Angel")
        XCTAssertEqual(result.stats.topPerson?.times, 2)
        XCTAssertEqual(result.stats.topPlace, "Casa Mono")
    }

    func testHomeHeroAndHustler() {
        let chores = (8...12).map { done("Chore \($0)", day: $0) }
        XCTAssertEqual(Wrap.result(week, items: chores, now: now, calendar: calendar).vibe, .home)
        let work = (8...12).map { done("Report \($0)", day: $0, area: .work) }
        XCTAssertEqual(Wrap.result(week, items: work, now: now, calendar: calendar).vibe, .hustler)
    }

    func testABitOfEverythingIsBalanced() {
        let items = [done("A", day: 8), done("B", day: 9)]
        XCTAssertEqual(Wrap.result(week, items: items, now: now, calendar: calendar).vibe, .balancer)
    }

    func testComebackWhenWayMoreThanLastWeek() {
        let last = (1...3).map { done("Old \($0)", day: $0 + 1) }  // Dec 2–4
        let this = (0..<9).map { done("New \($0)", day: 8 + $0 % 5) }
        let result = Wrap.result(week, items: last + this, now: now, calendar: calendar)
        XCTAssertEqual(result.vibe, .comeback)
        XCTAssertNotNil(result.last)
    }

    func testEarlyBird() {
        let items = (8...11).map { done("Thing \($0)", day: $0, hour: 8) }
        XCTAssertEqual(Wrap.result(week, items: items, now: now, calendar: calendar).stats.bonus, .earlyBird)
    }

    func testWrapNotificationOnlyWithSomethingToShow() {
        let wed = TestClock.date(2026, 12, 9, 10)
        let items = [done("A", day: 7), done("B", day: 8), plan("Dinner", day: 8)]
        let notes = NotificationPlanner.wraps(items: items, now: wed, weekly: true, monthly: false, calendar: calendar)
        XCTAssertEqual(notes.first?.fireDate, at(13, 19))
        XCTAssertEqual(notes.first?.title, "🎁 Your week is wrapped")
        XCTAssertTrue(NotificationPlanner.wraps(items: [], now: wed, weekly: true, monthly: true, calendar: calendar).isEmpty)
    }
}
