import XCTest
@testable import Wait

/// The phone's calendars in wait.: what shows, what's busy, nothing twice. Now = Wed Dec 9 2026, 10:00.
final class CalendarMirrorTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let home = CalendarMirror.Info(id: "home", title: "Home", source: "iCloud", color: 0x4A90D9)
    private let shifts = CalendarMirror.Info(id: "shifts", title: "Starbucks shifts", source: "iCloud", color: 0xE49B3C)
    private let holidays = CalendarMirror.Info(id: "hol", title: "US Holidays", source: "Subscribed", color: 0x9B6BC9,
                                               kind: .holidays)
    private var on: CalendarMirror.Prefs {
        var prefs = CalendarMirror.Prefs()
        prefs.on = true
        return prefs
    }

    private func event(_ title: String, _ start: Int, _ end: Int, day: Int = 9, in cal: String = "home") -> CalendarMirror.Event {
        CalendarMirror.Event(id: "\(title)-\(day)-\(start)", calendarId: cal, title: title,
                             start: TestClock.date(2026, 12, day, start), end: TestClock.date(2026, 12, day, end))
    }

    private func items(_ events: [CalendarMirror.Event], prefs: CalendarMirror.Prefs? = nil, mine: [Item] = [],
                       schedules: [Schedule] = []) -> [Item] {
        CalendarMirror.items(events, calendars: [home, shifts, holidays], prefs: prefs ?? on,
                             schedules: schedules, mine: mine, calendar: calendar)
    }

    func testOffShowsNothing() {
        XCTAssertTrue(items([event("Team sync", 14, 15)], prefs: CalendarMirror.Prefs()).isEmpty)
    }

    func testEventsBecomeReadOnlyPlans() {
        let shown = items([event("Team sync", 14, 15)])
        XCTAssertEqual(shown.count, 1)
        let item = shown[0]
        XCTAssertTrue(CalendarMirror.isEvent(item))
        XCTAssertEqual(CalendarMirror.calendarId(of: item), "home")
        XCTAssertEqual(item.kind, .plan)
        XCTAssertEqual(item.timePrecision, .exact)
        XCTAssertEqual(item.endAt, TestClock.date(2026, 12, 9, 15))
        XCTAssertFalse(CalendarMirror.isEvent(Item(title: "Mine")))
    }

    func testHolidaysStartOffAndCalendarsCanBeTurnedOff() {
        let party = event("Christmas", 0, 0, day: 25, in: "hol")
        XCTAssertTrue(items([party]).isEmpty)
        var prefs = on
        prefs.turnedOn = ["hol"]
        prefs.off = ["home"]
        let shown = items([party, event("Team sync", 14, 15)], prefs: prefs)
        XCTAssertEqual(shown.map(\.title), ["Christmas"])
    }

    func testSameThingInBothPlacesShowsOnce() {
        var dentist = Item(title: "Dentist")
        dentist.kind = .plan
        dentist.timePrecision = .exact
        dentist.startAt = TestClock.date(2026, 12, 9, 15, 5)
        let shown = items([event("dentist", 15, 16), event("Team sync", 14, 15)], mine: [dentist])
        XCTAssertEqual(shown.map(\.title), ["Team sync"])
        XCTAssertTrue(CalendarMirror.sameName("Dentist appointment", "dentist"))
        XCTAssertFalse(CalendarMirror.sameName("Gym", "Gymnastics meet"))
    }

    func testSameTimeAndSharedNameShowsOnce() {
        var visit = Item(title: "ADHD follow up with Dr. Cynthia")
        visit.kind = .plan
        visit.timePrecision = .exact
        visit.startAt = TestClock.date(2026, 12, 9, 15)
        let shown = items([event("Circle Medical appointment with Dr. Cynthia", 15, 16)], mine: [visit])
        XCTAssertTrue(shown.isEmpty)
        // Only common words in common: two different plans.
        XCTAssertFalse(CalendarMirror.sharesWord("Lunch with Jenny", "Lunch with Angel"))
        XCTAssertFalse(CalendarMirror.sharesWord("Doctor appointment", "Dentist appointment"))
        // A shared name at a different time isn't the same plan.
        visit.startAt = TestClock.date(2026, 12, 9, 17)
        XCTAssertEqual(items([event("Circle Medical appointment with Dr. Cynthia", 15, 16)], mine: [visit]).count, 1)
    }

    func testOneDayAllDayEventsGoInTheStripOnTop() {
        var birthday = event("Jenny's birthday", 0, 0, day: 10)
        birthday.isAllDay = true
        birthday.end = TestClock.day(11)
        let day = CalendarLayout.layout(items([birthday]), on: TestClock.day(10), calendar: calendar)
        XCTAssertEqual(day.allDay.map(\.title), ["Jenny's birthday"])
        XCTAssertTrue(day.blocks.isEmpty)
        // My own plans with no time stay in the day; to-dos with only a day go on top (49.4).
        var mine = Item(title: "Picnic")
        mine.kind = .plan
        mine.timePrecision = .day
        mine.startAt = TestClock.day(10)
        XCTAssertFalse(CalendarLayout.isAllDay(mine))
        var todo = mine
        todo.kind = .task
        XCTAssertTrue(CalendarLayout.isAllDay(todo))
    }

    func testAllDayOnTopAndNeverBusy() {
        var vacation = event("Vacation", 0, 0, day: 10)
        vacation.isAllDay = true
        vacation.end = TestClock.day(13)  // Thu–Sat
        var free = event("Mom in town", 12, 13)
        free.isFree = true
        var declined = event("Boring meeting", 9, 10)
        declined.declined = true
        let all = [vacation, free, declined, event("Team sync", 14, 15)]
        let shown = items(all)
        XCTAssertEqual(Set(shown.map(\.title)), ["Vacation", "Mom in town", "Team sync"])
        let trip = shown.first { $0.title == "Vacation" }
        XCTAssertEqual(trip?.timePrecision, .range)
        XCTAssertEqual(trip?.endAt, TestClock.day(12))
        let busy = CalendarMirror.busyItems(all, calendars: [home], prefs: on, schedules: [], mine: [], calendar: calendar)
        XCTAssertEqual(busy.map(\.title), ["Team sync"])
        var notBusy = on
        notBusy.countsBusy = false
        XCTAssertTrue(CalendarMirror.busyItems(all, calendars: [home], prefs: notBusy, schedules: [], mine: [],
                                               calendar: calendar).isEmpty)
    }

    func testOneDayAllDayIsADay() {
        var birthday = event("Mom's birthday", 0, 0, day: 11)
        birthday.isAllDay = true
        birthday.end = TestClock.day(12)
        XCTAssertEqual(items([birthday]).first?.timePrecision, .day)
    }

    func testUsedAsAScheduleMakesItWorkAndHidesTypedHours() {
        let starbucks = Schedule(name: "Starbucks", area: .work)
        let hospital = Schedule(name: "Hospital", area: .work)
        var prefs = on
        prefs.usedAs = ["shifts": starbucks.id]
        let shown = items([event("Shift", 13, 19, in: "shifts")], prefs: prefs, schedules: [starbucks, hospital])
        XCTAssertEqual(shown.first?.area, .work)
    }

    func testLinkedCalendarOnlyReplacesTypedHoursOnDaysItHasEvents() {
        var starbucks = Schedule(name: "Starbucks", area: .work)
        starbucks.kind = .weekly
        starbucks.week = (1...7).map { Schedule.DayHours(weekday: $0, start: 8 * 60, end: 17 * 60) }
        var prefs = on
        prefs.usedAs = ["shifts": starbucks.id]
        let calendars = [home, shifts, holidays]
        func typed(_ events: [CalendarMirror.Event], _ prefs: CalendarMirror.Prefs) -> [Schedule] {
            CalendarMirror.typed([starbucks], prefs: prefs, events: events, calendars: calendars, calendar: calendar)
        }
        func hours(_ schedules: [Schedule], day: Int) -> Int {
            Schedules.hours(schedules[0], on: TestClock.date(2026, 12, day, 0), calendar: calendar).count
        }

        // Nothing in the linked calendar: the typed hours stay, every day.
        XCTAssertEqual(hours(typed([], prefs), day: 9), 1)
        // One shift on the 9th: that day comes from the calendar, the 10th keeps the typed hours.
        let one = typed([event("Shift", 13, 19, day: 9, in: "shifts")], prefs)
        XCTAssertEqual(hours(one, day: 9), 0)
        XCTAssertEqual(hours(one, day: 10), 1)
        // Events in other calendars don't count.
        XCTAssertEqual(hours(typed([event("Lunch", 12, 13, day: 9)], prefs), day: 9), 1)
        // Calendar switched off, or not showing my calendar at all: typed hours everywhere.
        var off = prefs
        off.off = ["shifts"]
        XCTAssertEqual(hours(typed([event("Shift", 13, 19, day: 9, in: "shifts")], off), day: 9), 1)
        XCTAssertEqual(hours(typed([event("Shift", 13, 19, day: 9, in: "shifts")], CalendarMirror.Prefs()), day: 9), 1)
        XCTAssertEqual(CalendarMirror.linkedCalendar(of: starbucks.id, calendars: calendars, prefs: prefs)?.id, "shifts")
    }

    func testGuessesWorkAndSchool() {
        XCTAssertEqual(CalendarMirror.guess("Starbucks shifts"), .work)
        XCTAssertEqual(CalendarMirror.guess("Work"), .work)
        XCTAssertEqual(CalendarMirror.guess("Classes"), .school)
        XCTAssertEqual(CalendarMirror.guess("BIO 101 lectures"), .school)
        XCTAssertNil(CalendarMirror.guess("Home"))
        XCTAssertNil(CalendarMirror.guess("Workout"))
    }

    func testAsksOnceAboutWorkLookingCalendars() {
        XCTAssertEqual(CalendarMirror.toAsk([home, shifts], prefs: on)?.0.id, "shifts")
        var asked = on
        asked.asked = ["shifts"]
        XCTAssertNil(CalendarMirror.toAsk([home, shifts], prefs: asked))
        var linked = on
        linked.usedAs = ["shifts": "s1"]
        XCTAssertNil(CalendarMirror.toAsk([home, shifts], prefs: linked))
        XCTAssertNil(CalendarMirror.toAsk([home, shifts], prefs: CalendarMirror.Prefs()))
    }

    func testWaitAlertsOnlyForCalendarsSetToWait() {
        var dentist = event("Dentist", 15, 16)
        dentist.alertMinutes = [30]
        let sync = event("Team sync", 14, 15, in: "shifts")
        // Default: the Calendar app lets me know, wait. stays quiet.
        XCTAssertTrue(CalendarMirror.alerts([dentist, sync], prefs: on).isEmpty)
        var mine = on
        mine.waitAlerts = ["home"]
        let alerts = CalendarMirror.alerts([dentist, sync], prefs: mine)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.values.first, [30])  // its own time
        var allDay = event("Day off", 0, 0)
        allDay.isAllDay = true
        XCTAssertFalse(CalendarMirror.wantsReminder(allDay, prefs: mine))
    }

    func testOldSavedSettingsStillLoad() throws {
        let old = #"{"on":true,"off":["hol"],"turnedOn":[],"countsBusy":true,"remindsToo":true,"chatSees":false,"usedAs":{},"asked":[]}"#
        let prefs = try JSONDecoder().decode(CalendarMirror.Prefs.self, from: Data(old.utf8))
        XCTAssertTrue(prefs.on)
        XCTAssertFalse(prefs.chatSees)
        XCTAssertTrue(prefs.waitAlerts.isEmpty)
    }

    func testPickedColorAndTag() {
        var prefs = on
        XCTAssertEqual(CalendarMirror.color(home, prefs: prefs), 0x4A90D9)
        prefs.colors = ["home": 0xD9534F]
        XCTAssertEqual(CalendarMirror.color(home, prefs: prefs), 0xD9534F)
        XCTAssertEqual(CalendarMirror.tag(home), "iCloud · Home")
        XCTAssertEqual(CalendarMirror.tag(CalendarMirror.Info(id: "w", title: "Work", source: "someone@gmail.com", color: 0)),
                       "Google · Work")
    }

    func testMakeItAWaitPlanHidesTheCalendarCopy() {
        let sync = items([event("Team sync", 14, 15)])[0]
        let plan = CalendarMirror.asPlan(sync)
        XCTAssertFalse(CalendarMirror.isEvent(plan))
        XCTAssertEqual(plan.startAt, sync.startAt)
        XCTAssertTrue(items([event("Team sync", 14, 15)], mine: [plan]).isEmpty)
    }
}
