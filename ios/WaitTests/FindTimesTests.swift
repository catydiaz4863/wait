import XCTest
@testable import Wait

/// Find times, a few at a time (section 30). Now = Wed Dec 9 2026, 10:00.
final class FindTimesTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now
    private let hours = Slotting.Window(start: 9 * 60, end: 21 * 60)

    private func must(_ title: String) -> Item {
        var item = Item(title: title)
        item.importance = .must
        return item
    }

    private func onDay(_ title: String, _ day: Int) -> Item {
        var item = Item(title: title)
        item.timePrecision = .day
        item.startAt = TestClock.day(day)
        return item
    }

    func testRoughlyWhen() {
        let week = FindTimes.days(.thisWeek, now: now, calendar: calendar)
        XCTAssertEqual(week.first, TestClock.day(9))
        XCTAssertEqual(week.count, 7)
        let next = FindTimes.days(.nextWeek, now: now, calendar: calendar)
        XCTAssertEqual(next.first, TestClock.day(14), "Next week starts Monday")
        XCTAssertEqual(next.count, 7)
        XCTAssertEqual(FindTimes.days(.thisMonth, now: now, calendar: calendar).count, 30)
        XCTAssertEqual(FindTimes.days(.day(TestClock.date(2027, 1, 12, 15)), now: now, calendar: calendar),
                       [TestClock.date(2027, 1, 12)], "Next month works")
        XCTAssertTrue(FindTimes.days(.day(TestClock.day(1)), now: now, calendar: calendar).isEmpty, "Not in the past")
    }

    func testTopThreeAreTheOnesThatMatter() {
        let laundry = onDay("Laundry", 11)
        let closet = onDay("Closet", 12)
        let passport = must("Renew passport")
        let tax = must("Taxes")
        let top = FindTimes.top([laundry, closet, passport, tax], now: now, calendar: calendar)
        XCTAssertEqual(top.map(\.title), ["Renew passport", "Taxes", "Laundry"])
    }

    func testPickADayPutsItThere() {
        let dentist = must("Dentist checkup")
        let day = TestClock.date(2027, 1, 12)
        let plan = FindTimes.plan([dentist], when: .day(day), among: [], hours: hours, now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 1)
        XCTAssertTrue(calendar.isDate(plan[0].startAt!, inSameDayAs: day))
        XCTAssertEqual(plan[0].timePrecision, .exact)
    }

    func testADayAlreadySetIsKept() {
        let laundry = onDay("Laundry", 12)
        let plan = FindTimes.plan([laundry], when: .nextWeek, among: [], hours: hours, now: now, calendar: calendar)
        XCTAssertTrue(calendar.isDate(plan[0].startAt!, inSameDayAs: TestClock.day(12)), "Saturday stays Saturday")
    }

    func testThisAfternoonWhenItsAlreadyEvening() {
        // The bug: "Pick up dry cleaning · this afternoon" at 5:05 PM said "No free time there".
        var errand = Item(title: "Pick up dry cleaning")
        errand.timePrecision = .partOfDay
        errand.partOfDay = .afternoon
        errand.startAt = TestClock.day(9)
        let evening = TestClock.date(2026, 12, 9, 17, 5)
        for when in [FindTimes.When.thisWeek, .nextWeek, .thisMonth] {
            let plan = FindTimes.plan([errand], when: when, among: [], hours: hours, now: evening, calendar: calendar)
            XCTAssertEqual(plan.count, 1, "\(when.label) finds a time")
            XCTAssertGreaterThan(plan[0].startAt!, evening)
        }
        let next = FindTimes.plan([errand], when: .nextWeek, among: [], hours: hours, now: evening, calendar: calendar)
        XCTAssertGreaterThanOrEqual(next[0].startAt!, TestClock.day(14), "Next week means next week")
    }

    func testChangeMovesJustThatOne() {
        let a = must("A"), b = must("B")
        let plan = FindTimes.plan([a, b], when: .thisWeek, among: [], hours: hours, now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 2)
        XCTAssertNotEqual(plan[0].startAt, plan[1].startAt, "Each one is busy for the next")
        let others = FindTimes.alternatives(for: a, planned: plan, when: .thisWeek, among: [], hours: hours,
                                            now: now, calendar: calendar)
        XCTAssertFalse(others.isEmpty)
        XCTAssertFalse(others.contains(plan[0].startAt!))
        let moved = FindTimes.move(a.id, to: others[0], in: plan)
        XCTAssertEqual(moved[0].startAt, others[0])
        XCTAssertEqual(moved[0].endAt!.timeIntervalSince(moved[0].startAt!),
                       plan[0].endAt!.timeIntervalSince(plan[0].startAt!), "Same length")
        XCTAssertEqual(moved[1], plan[1])
    }
}
