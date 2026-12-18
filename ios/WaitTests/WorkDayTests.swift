import XCTest
@testable import Wait

final class WorkDayTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private func day(_ key: String) -> Date { Habits.date(fromKey: key, calendar: calendar)! }
    private func at(_ key: String, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(key))!
    }
    // 2026-12-07 is a Monday.
    private var work: Schedule {
        Schedule(name: "St. David’s", week: (2...6).map { .init(weekday: $0, start: 7 * 60, end: 15 * 60) })
    }

    func testTodayCardFillsUpThenGoesAway() {
        let before = WorkDay.today([work], now: at("2026-12-07", 6), calendar: calendar)
        XCTAssertEqual(before?.line, "Starts in 1 hour")
        XCTAssertEqual(before?.progress, 0)
        let during = WorkDay.today([work], now: at("2026-12-07", 12), calendar: calendar)
        XCTAssertEqual(during?.line, "3 hours left")
        XCTAssertEqual(during?.progress ?? 0, 5.0 / 8.0, accuracy: 0.01)
        XCTAssertNil(WorkDay.today([work], now: at("2026-12-07", 16), calendar: calendar))
    }

    func testDayOff() {
        XCTAssertTrue(WorkDay.isDayOff([work], now: at("2026-12-12", 10), calendar: calendar))  // Saturday
        XCTAssertFalse(WorkDay.isDayOff([work], now: at("2026-12-07", 10), calendar: calendar))
        XCTAssertFalse(WorkDay.isDayOff([], now: at("2026-12-12", 10), calendar: calendar))
    }

    func testNextEarlyOneSkipsWakeUpsAndNoThanks() {
        let hospital = Schedule(name: "Hospital", kind: .changing, shifts: [.init(day: "2026-12-08", start: 5 * 60 + 45, end: 14 * 60)])
        let now = at("2026-12-07", 12)
        let early = WorkDay.nextEarly([hospital], now: now, wakes: [], declined: [], calendar: calendar)
        XCTAssertNotNil(early)
        let id = WorkDay.shiftId(early!, calendar: calendar)
        XCTAssertNil(WorkDay.nextEarly([hospital], now: now, wakes: [id], declined: [], calendar: calendar))
        XCTAssertNil(WorkDay.nextEarly([hospital], now: now, wakes: [], declined: [id], calendar: calendar))
        XCTAssertNil(WorkDay.nextEarly([work], now: now, wakes: [], declined: [], calendar: calendar))  // 7 AM isn't early
        XCTAssertEqual(WorkDay.standIn(id: id, schedules: [hospital], now: now, calendar: calendar)?.startAt,
                       at("2026-12-08", 5, 45))
    }

    func testUsualAddDayNeedsTwoTimes() {
        XCTAssertNil(WorkDay.usualAddDay([1]))
        XCTAssertEqual(WorkDay.usualAddDay([1, 3, 1]), 1)
        XCTAssertEqual(WorkDay.askBody(addDays: [1, 1]), "You usually get it on Sundays. Snap it and wait. fills in your shifts.")
    }

    private func shifts(until last: String) -> Schedule {
        Schedule(name: "Hospital", kind: .changing, shifts: [.init(day: "2026-12-07", start: 9 * 60, end: 17 * 60),
                                                              .init(day: last, start: 9 * 60, end: 17 * 60)])
    }

    func testAsksOnTheUsualDayElseTwoDaysBeforeTheLastShift() {
        let now = at("2026-12-07", 9)  // Monday
        let hospital = shifts(until: "2026-12-12")  // Saturday
        // Usually adds them on Wednesdays.
        XCTAssertEqual(WorkDay.askAt(hospital, addDays: [4, 4], notYetOn: nil, now: now, askHour: 17, calendar: calendar),
                       at("2026-12-09", 17))
        // Not known yet: 2 days before Saturday.
        XCTAssertEqual(WorkDay.askAt(hospital, addDays: [], notYetOn: nil, now: now, askHour: 17, calendar: calendar),
                       at("2026-12-10", 17))
        // Next week already in: no ask.
        XCTAssertNil(WorkDay.askAt(shifts(until: "2026-12-20"), addDays: [], notYetOn: nil, now: now, askHour: 17, calendar: calendar))
        // Same every week: never.
        XCTAssertNil(WorkDay.askAt(work, addDays: [], notYetOn: nil, now: now, askHour: 17, calendar: calendar))
    }

    func testNotYetAsksOnceMoreTheNextDayThenWaits() {
        let hospital = shifts(until: "2026-12-12")
        let now = at("2026-12-10", 18)
        XCTAssertEqual(WorkDay.askAt(hospital, addDays: [], notYetOn: "2026-12-10", now: now, askHour: 17, calendar: calendar),
                       at("2026-12-11", 17))
        XCTAssertNil(WorkDay.askAt(hospital, addDays: [], notYetOn: "done", now: now, askHour: 17, calendar: calendar))
    }

    func testEndsSoon() {
        XCTAssertEqual(WorkDay.endsSoon(shifts(until: "2026-12-09"), now: at("2026-12-07", 9), calendar: calendar), day("2026-12-09"))
        XCTAssertNil(WorkDay.endsSoon(shifts(until: "2026-12-12"), now: at("2026-12-07", 9), calendar: calendar))
    }

    func testANewWeekOfShiftsCounts() {
        let before = shifts(until: "2026-12-12")
        var after = before
        after.shifts.append(.init(day: "2026-12-15", start: 9 * 60, end: 17 * 60))
        XCTAssertTrue(WorkDay.addedNewWeek(before: before, after: after))
        XCTAssertFalse(WorkDay.addedNewWeek(before: after, after: after))
    }
}

final class ScheduleLookTests: XCTestCase {
    func testDefaultsWorkBoldSchoolSoftSecondJobStrong() {
        let first = Schedule(name: "Café", createdAt: Date(timeIntervalSince1970: 1))
        let second = Schedule(name: "Hospital", createdAt: Date(timeIntervalSince1970: 2))
        var school = Schedule(name: "ACC")
        school.area = .school
        let all = [second, first, school]
        XCTAssertEqual(ScheduleLook.of(first, among: all), .bold)
        XCTAssertEqual(ScheduleLook.of(second, among: all), .strong)
        XCTAssertEqual(ScheduleLook.of(school, among: all), .soft)
        var picked = second
        picked.color = "contrast"
        XCTAssertEqual(ScheduleLook.of(picked, among: all), .contrast)
    }

    func testWeekTotal() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let work = Schedule(name: "Work", week: [2, 3, 5, 6].map { .init(weekday: $0, start: 7 * 60, end: 15 * 60) }
            + [.init(weekday: 7, start: 5 * 60 + 45, end: 14 * 60)])
        let monday = Habits.date(fromKey: "2026-12-07", calendar: calendar)!
        let total = Schedules.weekTotal([work], area: .work, weekStart: monday, calendar: calendar)
        XCTAssertEqual(total.shifts, 5)
        XCTAssertEqual(total.minutes, 4 * 8 * 60 + 8 * 60 + 15)
        XCTAssertEqual(Schedules.hoursText(total.minutes), "40 hours")
        XCTAssertEqual(Schedules.hoursText(7 * 60 + 30), "7½ hours")
        XCTAssertEqual(Schedules.offText(total.offWeekdays), "Off Wed and Sun")
        XCTAssertEqual(total.earlyDay, Habits.date(fromKey: "2026-12-12", calendar: calendar))
    }
}

final class SchedulePhotoTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func testOnlyThePhotosDaysChangeAndHistoryStays() {
        let mine = Schedule(name: "St. David’s", kind: .changing, shifts: [
            .init(day: "2026-12-01", start: 7 * 60, end: 15 * 60),   // history
            .init(day: "2026-12-24", start: 7 * 60, end: 15 * 60),   // changes to 9 – 1
            .init(day: "2026-12-30", start: 7 * 60, end: 15 * 60),   // after the photo
        ])
        var read = mine
        read.shifts.removeAll { $0.day == "2026-12-24" }
        read.shifts += [.init(day: "2026-12-21", start: 7 * 60, end: 15 * 60),
                        .init(day: "2026-12-24", start: 9 * 60, end: 13 * 60),
                        .init(day: "2026-12-01", start: 8 * 60, end: 12 * 60)]  // a past day: never touched
        read.shifts.removeAll { $0.day == "2026-12-01" && $0.start == 7 * 60 }
        read.offDays = ["2026-12-25"]
        let review = SchedulePhoto.review(mine: mine, read: read, today: "2026-12-18", calendar: calendar)
        XCTAssertEqual(review.rows.map(\.day), ["2026-12-21", "2026-12-24", "2026-12-25"])
        XCTAssertEqual(review.rows[0].status, .new)
        XCTAssertEqual(review.rows[1].status, .changed)
        XCTAssertEqual(review.rows[1].was, "7 AM – 3 PM")
        XCTAssertEqual(review.rows[1].hours, "9 AM – 1 PM")
        XCTAssertEqual(review.rows[2].hours, "Off")
        let kept = review.merged.shifts.map(\.day)
        XCTAssertTrue(kept.contains("2026-12-01"))
        XCTAssertEqual(review.merged.shifts.first { $0.day == "2026-12-01" }?.start, 7 * 60)
        XCTAssertTrue(kept.contains("2026-12-30"))
    }

    func testTheSameHoursAreNotShownAsChanges() {
        let mine = Schedule(name: "Work", kind: .changing, shifts: [.init(day: "2026-12-21", start: 9 * 60, end: 17 * 60)])
        XCTAssertTrue(SchedulePhoto.review(mine: mine, read: mine, today: "2026-12-18", calendar: calendar).rows.isEmpty)
    }
}
