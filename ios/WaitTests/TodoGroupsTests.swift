import XCTest
@testable import Wait

/// ✅ To-dos (49): one place for every to-do. Now = Wed Dec 9 2026, 10:00 New York.
final class TodoGroupsTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func groups(_ items: [Item], letGo: Set<String> = []) -> TodoGroups {
        TodoGroups.build(items, letGo: letGo, now: now, calendar: calendar)
    }

    func testSortsEveryToDoIntoOneGroup() {
        let undated = Item(title: "Fix the bike light")
        let today = Item.on(9, "Text Ale back")
        let thursday = Item.on(10, "Dry cleaning")
        let nextMonth = Item.on(30, "Renew license")
        var due = Item(title: "Book dentist")
        due.dueAt = TestClock.date(2026, 12, 11, 17)
        let missed = Item.on(7, "Call about the lease")
        var someday = Item(title: "Try pottery")
        someday.kind = .plan
        var session = Item.on(9, "Study")
        session.sessionFor = "quiz"

        let g = groups([undated, today, thursday, nextMonth, due, missed, someday, session])
        XCTAssertEqual(g.today.map(\.title), ["Call about the lease", "Text Ale back"])
        XCTAssertEqual(g.thisWeek.map(\.title), ["Dry cleaning", "Book dentist"])
        XCTAssertEqual(g.later.map(\.title), ["Renew license"])
        XCTAssertEqual(g.anytime.map(\.title), ["Fix the bike light"])
        XCTAssertEqual(g.someday.map(\.title), ["Try pottery"])
        XCTAssertEqual(g.openCount, 6)  // work sessions and someday plans don't count
    }

    func testDoneTodayAndLetGo() {
        var done = Item.on(9, "Return library books")
        done.status = .done
        done.completedAt = now
        var doneYesterday = Item.on(8, "Old")
        doneYesterday.status = .done
        doneYesterday.completedAt = TestClock.date(2026, 12, 8, 12)
        let missed = Item.on(7, "Let go")
        let g = groups([done, doneYesterday, missed], letGo: [missed.id])
        XCTAssertEqual(g.doneToday.map(\.title), ["Return library books"])
        XCTAssertTrue(g.today.isEmpty)
    }

    func testTags() {
        func tag(_ item: Item) -> String? { TodoGroups.tag(item, now: now, calendar: calendar) }
        XCTAssertNil(tag(Item(title: "Anytime")))
        XCTAssertEqual(tag(.on(9)), "Today")
        XCTAssertEqual(tag(.on(10)), "Thu")
        XCTAssertEqual(tag(.on(7)), "From Mon")
        var timed = Item.on(9)
        timed.timePrecision = .exact
        timed.startAt = TestClock.date(2026, 12, 9, 14)
        XCTAssertTrue(tag(timed)?.hasPrefix("2:00") == true)  // just the time, today
        var due = Item(title: "Due")
        due.dueAt = TestClock.date(2026, 12, 11, 17)
        XCTAssertEqual(tag(due), "Due Fri")
    }
}
