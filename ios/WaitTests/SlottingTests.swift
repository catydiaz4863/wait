import XCTest
@testable import Wait

/// Picking free times for to-dos. Now = Wed Dec 9 2026, 10:00 New York.
final class SlottingTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func task(_ title: String, day: Int? = nil, part: PartOfDay? = nil, must: Bool = false) -> Item {
        var item = Item(title: title)
        item.kind = .task
        item.importance = must ? .must : .nice
        if let day {
            item.startAt = TestClock.day(day)
            item.timePrecision = part == nil ? .day : .partOfDay
            item.partOfDay = part
        }
        return item
    }

    private func plan(_ title: String, day: Int, from: Int, to: Int) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, from)
        item.endAt = TestClock.date(2026, 12, day, to)
        return item
    }

    func testWhatNeedsATime() {
        XCTAssertTrue(Slotting.needsTime(task("Laundry", day: 12)))
        XCTAssertTrue(Slotting.needsTime(task("Renew passport", must: true)))
        XCTAssertFalse(Slotting.needsTime(task("Learn guitar")))  // a maybe stays in Someday
        var planItem = task("Brunch", day: 13)
        planItem.kind = .plan
        XCTAssertFalse(Slotting.needsTime(planItem))  // plans keep their vagueness
        var timed = task("Dishes", day: 9)
        timed.timePrecision = .exact
        XCTAssertFalse(Slotting.needsTime(timed))
    }

    func testDayGetsFirstFreeStretchAroundPlans() {
        let busy = [plan("Brunch", day: 12, from: 9, to: 11), plan("Class", day: 12, from: 11, to: 12)]
        let picked = Slotting.scheduled(task("Laundry", day: 12), minutes: 90, among: busy, now: now, calendar: calendar)
        XCTAssertEqual(picked?.timePrecision, .exact)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 12, 12))
        XCTAssertEqual(picked?.endAt, TestClock.date(2026, 12, 12, 13, 30))
    }

    func testTodayStartsAfterNowOnAQuarterHour() {
        let later = TestClock.date(2026, 12, 9, 10, 7)
        let picked = Slotting.scheduled(task("Call landlord", day: 9), minutes: 15, among: [], now: later, calendar: calendar)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 9, 10, 30))  // 10:17 → 10:30
    }

    func testTonightStaysInTheEvening() {
        let picked = Slotting.scheduled(task("Dishes", day: 9, part: .evening), minutes: 20,
                                        among: [plan("Dinner", day: 9, from: 17, to: 19)], now: now, calendar: calendar)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 9, 19))
        XCTAssertNil(picked?.partOfDay)
    }

    func testNoRoomLeavesItAlone() {
        let late = TestClock.date(2026, 12, 9, 21, 25)
        XCTAssertNil(Slotting.scheduled(task("Dishes", day: 9), minutes: 30, among: [], now: late, calendar: calendar))
    }

    func testUndatedMustGoesToTheNextFreeDay() {
        let fullDay = plan("Work", day: 9, from: 8, to: 22)
        let picked = Slotting.scheduled(task("Renew passport", must: true), minutes: 60,
                                        among: [fullDay], now: now, calendar: calendar)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 10, 9))
    }

    func testMissedDayMovesForward() {
        let picked = Slotting.scheduled(task("Laundry", day: 5), minutes: 60, among: [], now: now, calendar: calendar)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 9, 10, 15))
    }

    func testLockedTripBlocksItsDays() {
        var trip = Item(title: "Miami")
        trip.kind = .plan
        trip.firmness = .locked
        trip.timePrecision = .range
        trip.startAt = TestClock.day(12)
        trip.endAt = TestClock.day(13)
        var weekend = task("Laundry", day: 12)
        weekend.timePrecision = .range
        weekend.endAt = TestClock.day(14)
        let picked = Slotting.scheduled(weekend, minutes: 60, among: [trip], now: now, calendar: calendar)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 14, 9))
    }

    func testSeveralDontOverlap() {
        let todo = [task("Laundry", day: 12), task("Dishes", day: 12)].map { (item: $0, minutes: Int?.some(60)) }
        let picked = Slotting.scheduleAll(todo, among: [], now: now, calendar: calendar)
        XCTAssertEqual(picked.map(\.startAt), [TestClock.date(2026, 12, 12, 9), TestClock.date(2026, 12, 12, 10)])
    }

    func testRoundingUp() {
        XCTAssertEqual(Slotting.roundedUp(TestClock.date(2026, 12, 9, 10, 15), calendar: calendar),
                       TestClock.date(2026, 12, 9, 10, 15))
        XCTAssertEqual(Slotting.roundedUp(TestClock.date(2026, 12, 9, 10, 16), calendar: calendar),
                       TestClock.date(2026, 12, 9, 10, 30))
        XCTAssertEqual(Slotting.roundedUp(TestClock.date(2026, 12, 9, 10, 15).addingTimeInterval(5), calendar: calendar),
                       TestClock.date(2026, 12, 9, 10, 30))
    }

    // MARK: - Through capture and the store

    func testCapturePicksTimesForNewTodosOnly() {
        let laundry = CapturedItem(
            title: "Laundry", kind: "task", importance: "must", firmness: "flexible", precision: "day",
            date: "2026-12-12", time: "", endDate: "", endTime: "", partOfDay: "", waitingOn: "", note: "",
            minutes: 90)
        var brunch = laundry
        brunch.title = "Brunch with Maya"
        brunch.kind = "plan"
        brunch.minutes = 0
        let plan = CaptureService.Plan(
            actions: [CaptureAction(type: .create, ref: "", item: laundry),
                      CaptureAction(type: .create, ref: "", item: brunch)],
            summary: "", question: "")

        let result = CaptureMapper.result(of: plan, context: [:], schedule: [], now: now, calendar: calendar)

        let picked = result.created.first { $0.title == "Laundry" }
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 12, 9))
        XCTAssertEqual(picked?.endAt, TestClock.date(2026, 12, 12, 10, 30))
        XCTAssertEqual(result.pickedTimes, Set([picked!.id]))
        XCTAssertEqual(result.created.first { $0.kind == .plan }?.timePrecision, .day)
    }

    func testFindTimesAndUndo() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        store.add([task("Laundry", day: 12), task("Learn guitar")])

        XCTAssertEqual(store.needingTimes.map(\.title), ["Laundry"])
        let result = store.applyTimes(store.planTimes(store.needingTimes, when: .thisWeek, now: now), now: now)
        XCTAssertEqual(result.changes.count, 1)
        XCTAssertEqual(store.items.first { $0.title == "Laundry" }?.timePrecision, .exact)
        XCTAssertTrue(store.needingTimes.isEmpty)

        store.undoCapture(result)
        XCTAssertEqual(store.items.first { $0.title == "Laundry" }?.timePrecision, .day)
    }
}
