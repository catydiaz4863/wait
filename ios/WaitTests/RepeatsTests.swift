import XCTest
@testable import Wait

/// Repeating things. Now = Wed Dec 9 2026, 10:00 New York; weeks start on Sunday.
final class RepeatsTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func dates(_ rule: RepeatRule, after start: Date, _ count: Int = 3) -> [Date] {
        Repeats.upcoming(rule, after: start, count: count, calendar: calendar)
    }

    private func repeating(_ title: String, _ rule: RepeatRule, at start: Date, exact: Bool = true,
                           must: Bool = false) -> Item {
        var item = Item(title: title)
        item.timePrecision = exact ? .exact : .day
        item.startAt = start
        item.repeatRule = rule
        item.importance = must ? .must : .nice
        return item
    }

    // MARK: Occurrences

    func testEveryDayAndEveryFewDays() {
        XCTAssertEqual(dates(RepeatRule(unit: .day), after: now),
                       [10, 11, 12].map { TestClock.date(2026, 12, $0, 10) })
        XCTAssertEqual(dates(RepeatRule(every: 3, unit: .day), after: now, 2),
                       [12, 15].map { TestClock.date(2026, 12, $0, 10) })
    }

    func testWeeklyOnSomeDays() {
        // Tue & Thu, from a Wednesday.
        XCTAssertEqual(dates(RepeatRule(unit: .week, weekdays: [3, 5]), after: TestClock.date(2026, 12, 9, 17)),
                       [10, 15, 17].map { TestClock.date(2026, 12, $0, 17) })
        // Every other Monday, from Monday Dec 7.
        XCTAssertEqual(dates(RepeatRule(every: 2, unit: .week, weekdays: [2]), after: TestClock.date(2026, 12, 7, 9), 2),
                       [TestClock.date(2026, 12, 21, 9), TestClock.date(2027, 1, 4, 9)])
        // No days given: the day it started on.
        XCTAssertEqual(dates(RepeatRule(unit: .week), after: now, 1), [TestClock.date(2026, 12, 16, 10)])
    }

    func testMonthlyKeepsTheDay() {
        // The 31st lands on the last day of shorter months, then goes back to the 31st.
        XCTAssertEqual(dates(RepeatRule(unit: .month), after: TestClock.date(2027, 1, 31, 9)),
                       [TestClock.date(2027, 2, 28, 9), TestClock.date(2027, 3, 31, 9), TestClock.date(2027, 4, 30, 9)])
        // "The 1st of every month", set on the 9th.
        XCTAssertEqual(dates(RepeatRule(unit: .month, monthDay: 1), after: TestClock.date(2026, 12, 9), 2),
                       [TestClock.date(2027, 1, 1), TestClock.date(2027, 2, 1)])
        // A later day this same month still counts.
        XCTAssertEqual(dates(RepeatRule(unit: .month, monthDay: 15), after: TestClock.date(2026, 12, 9), 1),
                       [TestClock.date(2026, 12, 15)])
    }

    func testYearlyAndUntil() {
        XCTAssertEqual(dates(RepeatRule(unit: .year), after: TestClock.date(2026, 12, 25), 2),
                       [TestClock.date(2027, 12, 25), TestClock.date(2028, 12, 25)])
        let shortRun = RepeatRule(unit: .day, until: TestClock.day(11))
        XCTAssertEqual(dates(shortRun, after: now, 5), [10, 11].map { TestClock.date(2026, 12, $0, 10) })
    }

    // MARK: The next one

    func testRentPaidLateMovesToNextMonth() {
        let rent = repeating("Rent", RepeatRule(unit: .month), at: TestClock.day(1), exact: false, must: true)
        let next = Repeats.next(after: rent, now: now, calendar: calendar)
        XCTAssertEqual(next?.startAt, TestClock.date(2027, 1, 1))
        XCTAssertNotEqual(next?.id, rent.id)
        XCTAssertEqual(next?.seriesId, rent.id)
        XCTAssertEqual(next?.status, .open)
        XCTAssertEqual(next?.repeatRule, rent.repeatRule)
    }

    func testDoingAnOverdueOneTodayCoversToday() {
        let meds = repeating("Meds", RepeatRule(unit: .day), at: TestClock.date(2026, 12, 6, 9))
        XCTAssertEqual(Repeats.next(after: meds, now: now, calendar: calendar)?.startAt, TestClock.date(2026, 12, 10, 9))
        let today = repeating("Meds", RepeatRule(unit: .day), at: TestClock.date(2026, 12, 9, 21))
        XCTAssertEqual(Repeats.next(after: today, now: now, calendar: calendar)?.startAt,
                       TestClock.date(2026, 12, 10, 21))
    }

    func testDoneEarlyGoesToTheOneAfter() {
        var therapy = repeating("Therapy", RepeatRule(unit: .week), at: TestClock.date(2026, 12, 15, 17))
        therapy.endAt = TestClock.date(2026, 12, 15, 18)
        let next = Repeats.next(after: therapy, now: now, calendar: calendar)
        XCTAssertEqual(next?.startAt, TestClock.date(2026, 12, 22, 17))
        XCTAssertEqual(next?.endAt, TestClock.date(2026, 12, 22, 18))  // still an hour
    }

    func testSeriesEnds() {
        let last = repeating("Class", RepeatRule(unit: .week, until: TestClock.day(12)), at: TestClock.date(2026, 12, 9, 18))
        XCTAssertNil(Repeats.next(after: last, now: now, calendar: calendar))
    }

    func testMissedOneCatchesUp() {
        // Trash night on Mondays, not marked: next Monday, same item.
        let trash = repeating("Trash out", RepeatRule(unit: .week), at: TestClock.day(7), exact: false)
        let caught = Repeats.caughtUp(trash, now: now, calendar: calendar)
        XCTAssertEqual(caught?.id, trash.id)
        XCTAssertEqual(caught?.startAt, TestClock.day(14))
        // A daily one catches up to today.
        let water = repeating("Water", RepeatRule(unit: .day), at: TestClock.day(6), exact: false)
        XCTAssertEqual(Repeats.caughtUp(water, now: now, calendar: calendar)?.startAt, TestClock.day(9))
    }

    // MARK: On the calendar

    func testCalendarCopies() {
        let meds = repeating("Meds", RepeatRule(unit: .day), at: TestClock.date(2026, 12, 9, 21))
        var done = meds
        done.id = "done"
        done.status = .done
        let copies = Repeats.projections([meds, done], through: TestClock.date(2026, 12, 12, 23), calendar: calendar)
        XCTAssertEqual(copies.compactMap(\.startAt), [10, 11, 12].map { TestClock.date(2026, 12, $0, 21) })
        XCTAssertTrue(copies.allSatisfy { Repeats.isProjection($0) })
        XCTAssertEqual(Set(copies.map { Repeats.sourceId(of: $0) }), [meds.id])
        XCTAssertFalse(Repeats.isProjection(meds))
    }

    // MARK: Words

    func testDescriptions() {
        let wednesday = now
        func say(_ rule: RepeatRule) -> String { Repeats.describe(rule, start: wednesday, calendar: calendar) }
        XCTAssertEqual(say(RepeatRule(unit: .day)), "Every day")
        XCTAssertEqual(say(RepeatRule(every: 3, unit: .day)), "Every 3 days")
        XCTAssertEqual(say(RepeatRule(unit: .week)), "Every Wed")
        XCTAssertEqual(say(RepeatRule(unit: .week, weekdays: [5, 3])), "Every Tue & Thu")
        XCTAssertEqual(say(RepeatRule(unit: .week, weekdays: [2, 3, 4, 5, 6])), "Every weekday")
        XCTAssertEqual(say(RepeatRule(every: 2, unit: .week, weekdays: [2])), "Every 2 weeks on Mon")
        XCTAssertEqual(say(RepeatRule(unit: .month, monthDay: 1)), "Every month on the 1st")
        XCTAssertEqual(say(RepeatRule(unit: .month)), "Every month on the 9th")
        XCTAssertEqual(say(RepeatRule(unit: .year)), "Every year")
        XCTAssertEqual(say(RepeatRule(unit: .day, until: TestClock.day(20))), "Every day until Dec 20")
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 31].map { Repeats.ordinal($0) },
                       ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "23rd", "31st"])
    }

    // MARK: In the store

    func testDoneMakesTheNextAndUndoTakesItBack() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        store.clock = { TestClock.now }
        let water = repeating("Water the plants", RepeatRule(unit: .day), at: TestClock.date(2026, 12, 9, 8))
        store.add(water)

        store.complete(water)
        let open = store.items.filter { $0.status == .open }
        XCTAssertEqual(open.count, 1)
        XCTAssertEqual(open.first?.seriesId, water.id)
        XCTAssertEqual(open.first?.repeatRule, water.repeatRule)
        XCTAssertNotNil(open.first?.startAt)

        // Undo: the next one goes away again.
        store.reopen(try XCTUnwrap(store.items.first { $0.id == water.id }))
        XCTAssertEqual(store.items.filter { $0.status == .open }.map(\.id), [water.id])
    }

    func testSkippingAlsoMakesTheNextButDeletingStopsIt() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        store.clock = { TestClock.now }
        let gym = repeating("Gym class", RepeatRule(unit: .week), at: TestClock.date(2026, 12, 10, 7))
        store.add(gym)
        store.drop(gym)
        let next = try XCTUnwrap(store.items.first { $0.status == .open })
        XCTAssertEqual(next.startAt, TestClock.date(2026, 12, 17, 7))

        store.complete(next)  // twice in a row: still one open
        XCTAssertEqual(store.items.filter { $0.status == .open }.count, 1)

        store.delete(store.items.filter { $0.status == .open })
        XCTAssertTrue(store.items.filter { $0.status == .open }.isEmpty)
    }

    func testMissedNiceOnesMoveOnQuietly() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        store.clock = { TestClock.now }
        let trash = repeating("Trash out", RepeatRule(unit: .week), at: TestClock.day(7), exact: false)
        let rent = repeating("Rent", RepeatRule(unit: .month), at: TestClock.day(1), exact: false, must: true)
        store.add([trash, rent])
        store.runMaintenance(now: now)
        XCTAssertEqual(store.items.first { $0.id == trash.id }?.startAt, TestClock.day(14))
        // A must waits while Missed shows it (3 days), then the next one comes.
        XCTAssertEqual(store.items.first { $0.id == rent.id }?.startAt, TestClock.date(2027, 1, 1))
    }

    // MARK: From the chat

    private func said(_ title: String, date: String, repeats: CapturedRepeats?) -> CapturedItem {
        CapturedItem(title: title, kind: "task", importance: "nice", firmness: "flexible", precision: "day",
                     date: date, time: "", endDate: "", endTime: "", partOfDay: "", waitingOn: "", note: "",
                     repeats: repeats)
    }

    func testChatRepeatsBecomeRules() throws {
        let trash = CaptureMapper.item(
            from: said("Trash out", date: "2026-12-10",
                       repeats: CapturedRepeats(every: 1, unit: "week", weekdays: ["thu", "mon"], monthDay: 0, until: "")),
            calendar: calendar)
        XCTAssertEqual(trash?.repeatRule, RepeatRule(unit: .week, weekdays: [2, 5]))

        let rent = CaptureMapper.item(
            from: said("Rent", date: "2027-01-01",
                       repeats: CapturedRepeats(every: 1, unit: "month", weekdays: ["mon"], monthDay: 1, until: "2027-06-01")),
            calendar: calendar)
        XCTAssertEqual(rent?.repeatRule, RepeatRule(unit: .month, monthDay: 1, until: TestClock.date(2027, 6, 1)))

        XCTAssertNil(CaptureMapper.item(from: said("Once", date: "2026-12-10", repeats: .never), calendar: calendar)?.repeatRule)
        // And back again, for the item list sent to the chat.
        let rule = try XCTUnwrap(rent?.repeatRule)
        XCTAssertEqual(CaptureMapper.captured(rule, calendar: calendar),
                       CapturedRepeats(every: 1, unit: "month", weekdays: [], monthDay: 1, until: "2027-06-01"))
    }

    func testChatSkipKeepsGoingButStoppingEndsIt() {
        let therapy = repeating("Therapy", RepeatRule(unit: .week), at: TestClock.date(2026, 12, 10, 17))
        var copy = CaptureMapper.captured(from: therapy, calendar: calendar)
        let skip = CaptureMapper.change(CaptureAction(type: .drop, ref: "i1", item: copy), to: therapy,
                                        now: now, calendar: calendar)
        XCTAssertNotNil(skip?.after.repeatRule)

        copy.repeats = CapturedRepeats.never
        let stop = CaptureMapper.change(CaptureAction(type: .drop, ref: "i1", item: copy), to: therapy,
                                        now: now, calendar: calendar)
        XCTAssertNil(stop?.after.repeatRule)

        // An update from an older backend (no repeats at all) leaves the rule alone.
        copy.repeats = nil
        copy.title = "Therapy with Dr. Lee"
        let renamed = CaptureMapper.change(CaptureAction(type: .update, ref: "i1", item: copy), to: therapy,
                                           now: now, calendar: calendar)
        XCTAssertEqual(renamed?.after.repeatRule, therapy.repeatRule)
    }
}
