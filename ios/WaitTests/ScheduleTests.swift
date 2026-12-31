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

    func testAnEndedScheduleKeepsItsPast() {
        // Removed on Wed Dec 9 (W4): Monday's hours stay, Wednesday's and after go.
        var schedule = nineToFive
        schedule.endedOn = "2026-12-09"
        XCTAssertFalse(Schedules.hours(schedule, on: day("2026-12-07"), calendar: calendar).isEmpty)
        XCTAssertTrue(Schedules.hours(schedule, on: day("2026-12-09"), calendar: calendar).isEmpty)
        XCTAssertTrue(Schedules.hours(schedule, on: day("2026-12-14"), calendar: calendar).isEmpty)
        XCTAssertFalse(schedule.isCurrent)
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

final class CaptureScheduleTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private var now: Date { Habits.date(fromKey: "2026-12-07", calendar: calendar)! }

    private func wire(
        _ type: ScheduleActionWire.Kind, ref: String = "", kind: String = "weekly",
        week: [ScheduleActionWire.Day] = [], shifts: [ScheduleActionWire.Shift] = [], offDays: [String] = []
    ) -> ScheduleActionWire {
        ScheduleActionWire(type: type, scheduleRef: ref, name: "Hospital", area: "work", kind: kind,
                           week: week, rotation: nil, shifts: shifts, offDays: offDays)
    }

    func testSendsTheNextTwoWeeksOfHours() {
        let work = Schedule(name: "Work", week: [.init(weekday: 2, start: 9 * 60, end: 17 * 60)])
        let context = ScheduleContext.build([work], now: now, calendar: calendar)
        XCTAssertEqual(context.wire.first?.ref, "s1")
        XCTAssertEqual(context.wire.first?.days.count, 14)
        XCTAssertEqual(context.wire.first?.days.first, KnownSchedule.Day(date: "2026-12-07", hours: ["09:00-17:00"]))
        XCTAssertEqual(context.wire.first?.days[1].hours, [])
    }

    func testCreatesAWeeklySchedule() {
        let changes = CaptureMapper.scheduleChanges(
            [wire(.create, week: [.init(day: "mon", start: "09:00", end: "17:00"), .init(day: "fri", start: "9", end: "5")])],
            context: ScheduleContext(), now: now, calendar: calendar)
        XCTAssertEqual(changes.count, 1)
        XCTAssertNil(changes[0].before)
        XCTAssertEqual(changes[0].after.week, [.init(weekday: 2, start: 9 * 60, end: 17 * 60)])
        XCTAssertEqual(CaptureMapper.scheduleChanges([wire(.create)], context: ScheduleContext(), now: now, calendar: calendar).count, 0)
    }

    func testShiftsAndDaysOffGoOnTheRightSchedule() {
        let hospital = Schedule(name: "Hospital", kind: .changing)
        let context = ScheduleContext.build([hospital], now: now, calendar: calendar)
        let changes = CaptureMapper.scheduleChanges([
            wire(.shifts, ref: "s1", shifts: [.init(date: "2026-12-08", start: "19:00", end: "07:00"),
                                              .init(date: "2026-02-30", start: "07:00", end: "19:00")]),
            wire(.shifts, ref: "s1", offDays: ["2026-12-24"]),
            wire(.shifts, ref: "s9", offDays: ["2026-12-25"]),
        ], context: context, now: now, calendar: calendar)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes[0].before, hospital)
        XCTAssertEqual(changes[0].after.shifts, [.init(day: "2026-12-08", start: 19 * 60, end: 7 * 60)])
        XCTAssertEqual(changes[0].after.offDays, ["2026-12-24"])
        XCTAssertEqual(CaptureMapper.scheduleLine(changes[0]), "Hospital: 1 shift, 1 day off")
    }
}

final class ShiftHeadsUpTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private func day(_ key: String) -> Date { Habits.date(fromKey: key, calendar: calendar)! }

    private func night(_ schedules: [Schedule], wakes: Set<String> = [], nightBefore: Bool = true, earlyWake: Bool = true)
        -> [PlannedNotification] {
        WorkDay.nightBefore(schedules, today: day("2026-12-07"), days: 3, sweepHour: 20, sweepMinute: 0,
                            wakes: wakes, nightBefore: nightBefore, earlyWake: earlyWake, calendar: calendar)
    }

    func testTheNightBeforeEachWorkDayAtCheckInTime() {
        let work = Schedule(name: "St. David’s", week: (2...6).map { .init(weekday: $0, start: 9 * 60, end: 17 * 60) })
        let notes = night([work])
        XCTAssertEqual(notes.count, 3)  // Tue, Wed, Thu (Mon 7 is today)
        XCTAssertEqual(notes[0].title, "💼 Work tomorrow · 9 AM – 5 PM")
        XCTAssertEqual(notes[0].body, "St. David’s. Anything to get ready tonight?")
        XCTAssertEqual(notes[0].fireDate, calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day("2026-12-07")))
        XCTAssertTrue(night([work], nightBefore: false).isEmpty)
    }

    func testAnEarlyShiftOffersAWakeUpInstead() {
        let hospital = Schedule(name: "Hospital", kind: .changing, shifts: [.init(day: "2026-12-08", start: 5 * 60 + 45, end: 14 * 60)])
        let notes = night([hospital])
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(notes[0].title, "⏰ Early shift tomorrow · 5:45 AM")
        XCTAssertEqual(notes[0].category, .wakeOffer)
        XCTAssertEqual(notes[0].itemID, "shift-\(hospital.id)-2026-12-08")
        // A wake-up is already set: the plain heads-up.
        XCTAssertEqual(night([hospital], wakes: ["shift-\(hospital.id)-2026-12-08"]).first?.title, "💼 Work tomorrow · 5:45 AM – 2 PM")
        // Wake-up offers off: the plain heads-up too.
        XCTAssertEqual(night([hospital], earlyWake: false).first?.category, nil)
    }

    func testSchoolSaysSchool() {
        var classes = Schedule(name: "ACC", week: [.init(weekday: 3, start: 18 * 60, end: 21 * 60)])
        classes.area = .school
        XCTAssertEqual(night([classes]).first?.title, "🎓 School tomorrow · 6 PM – 9 PM")
    }
}

final class WorkHeadsUpTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func testAPlanDuringWorkGetsAHeadsUpButWorkThingsDoNot() {
        let monday = Habits.date(fromKey: "2026-12-07", calendar: calendar)!
        let work = Schedule(name: "Work", week: [.init(weekday: 2, start: 9 * 60, end: 17 * 60)])
        var brunch = Item(title: "Brunch")
        brunch.kind = .plan
        brunch.timePrecision = .exact
        brunch.startAt = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: monday)
        let notes = RealityCheck.notes(for: [brunch], among: [], hours: Slotting.day, schedules: [work],
                                       planning: .byTheHour, now: monday, calendar: calendar)
        XCTAssertEqual(notes.first?.kind, .duringWork)
        XCTAssertTrue(notes.first?.text.contains("Still want") ?? false)

        var standup = brunch
        standup.area = .work
        XCTAssertNil(RealityCheck.duringSchedule(standup, schedules: [work], calendar: calendar))

        var dinner = brunch
        dinner.startAt = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: monday)
        XCTAssertNil(RealityCheck.duringSchedule(dinner, schedules: [work], calendar: calendar))
    }
}

final class FreeTimeTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private func at(_ key: String, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Habits.date(fromKey: key, calendar: calendar)!)!
    }

    func testThreeTimesOnePerDayAroundWork() {
        // Monday 2026-12-07, 8 AM; work Mon–Wed 9–5.
        let work = Schedule(name: "Work", week: (2...4).map { .init(weekday: $0, start: 9 * 60, end: 17 * 60) })
        let busy = Schedules.busyItems([work], from: at("2026-12-07", 0), to: at("2026-12-14", 0), calendar: calendar)
        let found = CaptureMapper.freeTimes(
            FindTimeWire(title: "Groceries", minutes: 45, from: "2026-12-07", to: "2026-12-09", part: ""),
            among: busy, hours: Slotting.day, now: at("2026-12-07", 8), calendar: calendar)
        XCTAssertEqual(found?.options, [at("2026-12-07", 17), at("2026-12-08", 17), at("2026-12-09", 17)])
        XCTAssertEqual(found?.title, "Groceries")
    }

    func testMoreThanOneOnADayWhenThatsAllThereIs() {
        let found = CaptureMapper.freeTimes(
            FindTimeWire(title: "", minutes: 60, from: "2026-12-12", to: "2026-12-12", part: "evening"),
            among: [], hours: Slotting.day, now: at("2026-12-07", 8), calendar: calendar)
        XCTAssertEqual(found?.options.count, 2)  // 5 PM, then the next gap 90 min after
        XCTAssertEqual(found?.options.first, at("2026-12-12", 17))
        XCTAssertNil(CaptureMapper.freeTimes(nil, among: [], hours: Slotting.day, now: Date(), calendar: calendar))
    }

    func testAPickedTimeComesWithOthers() {
        var laundry = Item(title: "Laundry")
        laundry.kind = .task
        laundry.timePrecision = .day
        laundry.startAt = Habits.date(fromKey: "2026-12-12", calendar: calendar)
        let others = Slotting.alternatives(for: laundry, picked: at("2026-12-12", 9), minutes: 60, among: [],
                                           now: at("2026-12-07", 8), calendar: calendar)
        XCTAssertEqual(others.count, 2)
        XCTAssertFalse(others.contains(at("2026-12-12", 9)))
    }
}
