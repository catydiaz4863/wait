import XCTest
@testable import Wait

/// One date of a repeat: Skip, Delete (only this one, this and all after, the whole
/// series), the next day, and bringing a date back. Now = Wed Dec 9 2026, 10:00 New York.
final class RepeatDatesTests: XCTestCase {
    private let calendar = TestClock.calendar

    /// Yoga every Thursday at 6 PM; the real one is Thu Dec 10.
    private func yoga(_ rule: RepeatRule = RepeatRule(unit: .week)) -> Item {
        var item = Item(title: "Yoga")
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, 10, 18)
        item.endAt = TestClock.date(2026, 12, 10, 19)
        item.repeatRule = rule
        return item
    }

    private func upcoming(_ item: Item, _ count: Int = 3) -> [Date] {
        Repeats.upcoming(item.repeatRule!, after: item.startAt!, count: count, calendar: calendar)
    }

    // MARK: Logic

    func testASkippedDateIsOffEverywhere() {
        let skipped = Repeats.skipping(yoga(), on: TestClock.date(2026, 12, 17, 18), calendar: calendar)
        XCTAssertEqual(skipped.repeatRule?.skips, ["2026-12-17"])
        XCTAssertEqual(upcoming(skipped), [24, 31].map { TestClock.date(2026, 12, $0, 18) }
                       + [TestClock.date(2027, 1, 7, 18)])
        // Not on the calendar either.
        let copies = Repeats.projections([skipped], through: TestClock.date(2026, 12, 31, 23), calendar: calendar)
        XCTAssertEqual(copies.compactMap(\.startAt), [24, 31].map { TestClock.date(2026, 12, $0, 18) })
        // Finishing Dec 10 brings Dec 24, not the skipped Dec 17.
        XCTAssertEqual(Repeats.next(after: skipped, now: TestClock.now, calendar: calendar)?.startAt,
                       TestClock.date(2026, 12, 24, 18))
        XCTAssertEqual(Repeats.skippedDays(of: skipped, calendar: calendar), [TestClock.date(2026, 12, 17)])

        let back = Repeats.bringingBack(skipped, TestClock.date(2026, 12, 17), calendar: calendar)
        XCTAssertNil(back.repeatRule?.skips)
        XCTAssertEqual(upcoming(back, 1), [TestClock.date(2026, 12, 17, 18)])
    }

    func testOldSkipsAreLetGo() {
        var item = Repeats.skipping(yoga(), on: TestClock.date(2026, 12, 17, 18), calendar: calendar)
        item.startAt = TestClock.date(2026, 12, 24, 18)
        item = Repeats.skipping(item, on: TestClock.date(2026, 12, 31, 18), calendar: calendar)
        XCTAssertEqual(item.repeatRule?.skips, ["2026-12-31"])
    }

    func testThisAndAllAfterEndsTheDayBefore() {
        let item = yoga()
        let ended = Repeats.ending(item, before: TestClock.date(2026, 12, 24, 18), calendar: calendar)
        XCTAssertEqual(ended.repeatRule?.until, TestClock.date(2026, 12, 23))
        XCTAssertEqual(upcoming(ended), [TestClock.date(2026, 12, 17, 18)])
        XCTAssertEqual(Repeats.lastBefore(item, TestClock.date(2026, 12, 24, 18), calendar: calendar),
                       TestClock.date(2026, 12, 17, 18))
        XCTAssertEqual(Repeats.lastBefore(item, TestClock.date(2026, 12, 17, 18), calendar: calendar),
                       TestClock.date(2026, 12, 10, 18))
        XCTAssertNil(Repeats.lastBefore(item, TestClock.date(2026, 12, 10, 18), calendar: calendar))
    }

    func testOnlyThisOneOnTheRealDateMovesItOn() {
        let item = yoga()
        let moved = Repeats.movedPast(item, calendar: calendar)
        XCTAssertEqual(moved?.id, item.id)
        XCTAssertEqual(moved?.startAt, TestClock.date(2026, 12, 17, 18))
        XCTAssertEqual(moved?.endAt, TestClock.date(2026, 12, 17, 19))
        let last = yoga(RepeatRule(unit: .week, until: TestClock.date(2026, 12, 12)))
        XCTAssertNil(Repeats.movedPast(last, calendar: calendar))
    }

    func testNextDayIsAOneOff() throws {
        let item = yoga()
        let single = try XCTUnwrap(Repeats.dayAfter(item, from: TestClock.date(2026, 12, 17, 18),
                                                    now: TestClock.now, calendar: calendar))
        XCTAssertNotEqual(single.id, item.id)
        XCTAssertNil(single.repeatRule)
        XCTAssertNil(single.seriesId)
        XCTAssertEqual(single.startAt, TestClock.date(2026, 12, 18, 18))
        XCTAssertEqual(single.endAt, TestClock.date(2026, 12, 18, 19))
        // Every day: the next day already has one.
        XCTAssertNil(Repeats.dayAfter(yoga(RepeatRule(unit: .day)), from: TestClock.date(2026, 12, 12, 18),
                                      now: TestClock.now, calendar: calendar))
    }

    func testOldRulesStillDecode() throws {
        let json = #"{"every":1,"unit":"week","weekdays":[5]}"#
        let rule = try JSONDecoder().decode(RepeatRule.self, from: Data(json.utf8))
        XCTAssertNil(rule.skips)
        XCTAssertEqual(rule.weekdays, [5])
    }

    // MARK: Store

    private func makeStore() -> ItemStore {
        let store = ItemStore(database: try! AppDatabase.empty(), calendar: calendar)
        store.clock = { TestClock.now }
        store.add(yoga())
        return store
    }

    func testSkipAndDeleteOnALaterDateLeaveTheRest() throws {
        let store = makeStore()
        let later = TestClock.date(2026, 12, 17, 18)
        store.skip(store.items[0], on: later)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].status, .open)
        XCTAssertEqual(store.items[0].startAt, TestClock.date(2026, 12, 10, 18))
        XCTAssertEqual(store.items[0].repeatRule?.skips, ["2026-12-17"])

        store.deleteOne(store.items[0], on: TestClock.date(2026, 12, 24, 18))
        XCTAssertEqual(store.items[0].repeatRule?.skips, ["2026-12-17", "2026-12-24"])

        store.bringBack(store.items[0], on: TestClock.date(2026, 12, 17))
        XCTAssertEqual(store.items[0].repeatRule?.skips, ["2026-12-24"])

        store.deleteFrom(store.items[0], on: TestClock.date(2026, 12, 31, 18))
        XCTAssertEqual(store.items[0].repeatRule?.until, TestClock.date(2026, 12, 30))
        store.keepGoing(store.items[0])
        XCTAssertNil(store.items[0].repeatRule?.until)
    }

    func testOnTheRealDate() throws {
        // Skip: crossed off as before, and the next one comes.
        var store = makeStore()
        store.skip(store.items[0], on: TestClock.date(2026, 12, 10, 18))
        let open = store.items.filter { $0.status == .open }
        XCTAssertEqual(open.compactMap(\.startAt), [TestClock.date(2026, 12, 17, 18)])

        // Only this one: the same item, on the next date.
        store = makeStore()
        let id = store.items[0].id
        store.deleteOne(store.items[0], on: TestClock.date(2026, 12, 10, 18))
        XCTAssertEqual(store.items.map(\.id), [id])
        XCTAssertEqual(store.items[0].startAt, TestClock.date(2026, 12, 17, 18))

        // This and all after, from here: the series is gone.
        store = makeStore()
        store.deleteFrom(store.items[0], on: TestClock.date(2026, 12, 10, 18))
        XCTAssertTrue(store.items.isEmpty)
    }

    func testNextDayMovesJustThatDate() {
        let store = makeStore()
        store.moveToNextDay(store.items[0], from: TestClock.date(2026, 12, 17, 18))
        let series = store.items.first { $0.repeatRule != nil }
        XCTAssertEqual(series?.repeatRule?.skips, ["2026-12-17"])
        let single = store.items.first { $0.repeatRule == nil }
        XCTAssertEqual(single?.startAt, TestClock.date(2026, 12, 18, 18))
    }
}
