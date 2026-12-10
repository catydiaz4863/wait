import XCTest
@testable import Wait

final class ScheduleTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private func day(_ key: String) -> Date { Habits.date(fromKey: key, calendar: calendar)! }
    private func at(_ key: String, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(key))!
    }

    private var nineToFive: Schedule {
        Schedule(name: "Work", week: (2...6).map { .init(weekday: $0, start: 9 * 60, end: 17 * 60) })
    }

    // 2026-12-07 is a Monday.

    func testWeeklyHoursAndWeekends() {
        XCTAssertEqual(Schedules.hours(nineToFive, on: day("2026-12-07"), calendar: calendar).first?.start, 9 * 60)
        XCTAssertTrue(Schedules.hours(nineToFive, on: day("2026-12-12"), calendar: calendar).isEmpty)  // Saturday
    }

    func testDayOffAndChangedDay() {
        var schedule = nineToFive
        schedule.offDays = ["2026-12-08"]
        schedule.shifts = [.init(day: "2026-12-09", start: 12 * 60, end: 20 * 60)]
        XCTAssertTrue(Schedules.hours(schedule, on: day("2026-12-08"), calendar: calendar).isEmpty)
        XCTAssertEqual(Schedules.hours(schedule, on: day("2026-12-09"), calendar: calendar).first?.start, 12 * 60)
    }

    func testChangingScheduleIsOnlyItsShifts() {
        let schedule = Schedule(name: "Café", kind: .changing, shifts: [.init(day: "2026-12-10", start: 14 * 60, end: 22 * 60)])
        XCTAssertEqual(Schedules.hours(schedule, on: day("2026-12-10"), calendar: calendar).count, 1)
        XCTAssertTrue(Schedules.hours(schedule, on: day("2026-12-11"), calendar: calendar).isEmpty)
    }

    func testRotationDays() {
        let rotation = Schedule.Rotation(on: 4, off: 3, unit: .days, startDay: "2026-12-01")
        // Dec 1–4 on, 5–7 off, 8 on again.
        XCTAssertTrue(Schedules.isOn(rotation, day: day("2026-12-04"), calendar: calendar))
        XCTAssertFalse(Schedules.isOn(rotation, day: day("2026-12-05"), calendar: calendar))
        XCTAssertTrue(Schedules.isOn(rotation, day: day("2026-12-08"), calendar: calendar))
        // Before the start date it still follows the pattern backwards.
        XCTAssertFalse(Schedules.isOn(rotation, day: day("2026-11-30"), calendar: calendar))
    }

    func testRotationMonths() {
        let rotation = Schedule.Rotation(on: 3, off: 3, unit: .months, startDay: "2026-01-01")
        XCTAssertTrue(Schedules.isOn(rotation, day: day("2026-03-31"), calendar: calendar))
        XCTAssertFalse(Schedules.isOn(rotation, day: day("2026-04-01"), calendar: calendar))
        XCTAssertTrue(Schedules.isOn(rotation, day: day("2026-07-15"), calendar: calendar))
    }

    func testNightShiftRunsPastMidnight() {
        let nights = Schedule(name: "Hospital", week: [.init(weekday: 2, start: 19 * 60, end: 7 * 60)])
        // Monday 7 PM to Tuesday 7 AM: a plan at Tuesday 6 AM lands on it.
        let hit = Schedules.overlap([nights], start: at("2026-12-08", 6), end: nil, calendar: calendar)
        XCTAssertEqual(hit?.name, "Hospital")
        XCTAssertEqual(hit?.end, at("2026-12-08", 7))
        XCTAssertNil(Schedules.overlap([nights], start: at("2026-12-08", 8), end: nil, calendar: calendar))
    }

    func testOverlapForBrunchDuringWork() {
        let hit = Schedules.overlap([nineToFive], start: at("2026-12-09", 11), end: at("2026-12-09", 12, 30), calendar: calendar)
        XCTAssertEqual(hit?.start, at("2026-12-09", 9))
        XCTAssertNil(Schedules.overlap([nineToFive], start: at("2026-12-09", 17), end: at("2026-12-09", 18), calendar: calendar))
    }

    func testSummaries() {
        XCTAssertEqual(Schedules.summary(nineToFive), "Mon–Fri 9 AM – 5 PM")
        let classes = Schedule(name: "Classes", area: .school, week: [
            .init(weekday: 2, start: 10 * 60, end: 14 * 60), .init(weekday: 4, start: 10 * 60, end: 14 * 60),
            .init(weekday: 6, start: 9 * 60, end: 12 * 60),
        ])
        XCTAssertEqual(Schedules.summary(classes), "Mon, Wed 10 AM – 2 PM; Fri 9 AM – 12 PM")
        let rotation = Schedule(name: "Rig", kind: .rotation,
                                rotation: .init(on: 3, off: 3, unit: .months, startDay: "2026-01-01", start: 6 * 60, end: 18 * 60))
        XCTAssertEqual(Schedules.summary(rotation), "3 months on, 3 off · 6 AM – 6 PM")
        XCTAssertEqual(Schedules.days([1, 7]), "Sat, Sun")  // Monday first
    }
}
