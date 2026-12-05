import XCTest
@testable import Wait

final class AgendaTests: XCTestCase {
    private func build(_ items: [Item]) -> Agenda {
        Agenda.build(from: items, now: TestClock.now, calendar: TestClock.calendar)
    }

    func testUndatedItemsGoToAnytimeOrWaiting() {
        var loop = Item(title: "Hear back from landlord")
        loop.kind = .loop
        loop.status = .waiting
        var money = Item(title: "Hannah owes me $25")
        money.kind = .money
        let task = Item(title: "Buy clothes")

        let agenda = build([loop, money, task])

        XCTAssertEqual(agenda.anytime.map(\.title), ["Buy clothes"])
        XCTAssertEqual(Set(agenda.waiting.map(\.title)), ["Hear back from landlord", "Hannah owes me $25"])
        XCTAssertTrue(agenda.today.isEmpty)
    }

    func testDatedItemsLandInTodayUpcomingOrLater() {
        let agenda = build([
            .on(9, "Today"),
            .on(10, "Tomorrow"),
            .on(16, "Last upcoming day"),
            .on(17, "First later day"),
        ])

        XCTAssertEqual(agenda.today.map(\.title), ["Today"])
        XCTAssertEqual(agenda.upcoming.map(\.day), [TestClock.day(10), TestClock.day(16)])
        XCTAssertEqual(agenda.upcoming.first?.items.map(\.title), ["Tomorrow"])
        XCTAssertEqual(agenda.later.map(\.title), ["First later day"])
    }

    func testOverdueOpenItemsCarryIntoTodayFirst() {
        var lunch = Item.on(9, "Lunch", precision: .exact)
        lunch.startAt = TestClock.date(2026, 12, 9, 12)
        var rent = Item.on(7, "Pay rent")
        rent.importance = .must

        let agenda = build([lunch, rent])

        XCTAssertEqual(agenda.today.map(\.title), ["Pay rent", "Lunch"])
        XCTAssertTrue(rent.isOverdue(now: TestClock.now, calendar: TestClock.calendar))
    }

    func testMissedNiceToHaveLeavesToday() {
        let mall = Item.on(7, "Go to the mall")  // nice by default

        let agenda = build([mall])

        XCTAssertTrue(agenda.today.isEmpty)
        XCTAssertEqual(agenda.anytime.map(\.title), ["Go to the mall"])
    }

    func testDoneThisWeekIsRolling() {
        func done(_ day: Int) -> Item {
            var item = Item(title: "Done \(day)")
            item.status = .done
            item.completedAt = TestClock.date(2026, 12, day, 9)
            return item
        }
        // Dec 3–9 are within 7 days of Dec 9 10:00; Dec 1 is not.
        let agenda = build([done(1), done(3), done(8), done(9)])

        XCTAssertEqual(agenda.doneThisWeek, 3)
        XCTAssertEqual(agenda.doneToday.count, 1)
    }

    func testRangeCoveringTodayShowsToday() {
        var trip = Item.on(8, "Trip", precision: .range)
        trip.endAt = TestClock.day(11)

        XCTAssertEqual(build([trip]).today.map(\.title), ["Trip"])
    }

    func testDoneAndDroppedItems() {
        var doneToday = Item(title: "Done today")
        doneToday.status = .done
        doneToday.completedAt = TestClock.date(2026, 12, 9, 8)
        var doneYesterday = Item(title: "Done yesterday")
        doneYesterday.status = .done
        doneYesterday.completedAt = TestClock.date(2026, 12, 8, 8)
        var dropped = Item.on(9, "Dropped")
        dropped.status = .dropped

        let agenda = build([doneToday, doneYesterday, dropped])

        XCTAssertEqual(agenda.doneToday.map(\.title), ["Done today"])
        XCTAssertTrue(agenda.today.isEmpty)
        XCTAssertTrue(agenda.anytime.isEmpty)
    }

    func testOrderingWithinADay() {
        let allDay = Item.on(10, "All day")
        var morning = Item.on(10, "Morning", precision: .partOfDay)
        morning.partOfDay = .morning
        var eight = Item.on(10, "8am", precision: .exact)
        eight.startAt = TestClock.date(2026, 12, 10, 8)

        let agenda = build([morning, eight, allDay])

        XCTAssertEqual(agenda.upcoming.first?.items.map(\.title), ["All day", "8am", "Morning"])
    }
}
