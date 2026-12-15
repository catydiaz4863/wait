import XCTest
@testable import Wait

/// Plans made from calendar events, and the same event in two calendars. Now = Wed Dec 9 2026, 10:00.
final class CalendarLinksTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let home = CalendarMirror.Info(id: "home", title: "Home", source: "iCloud", color: 0x4A90D9)
    private let work = CalendarMirror.Info(id: "work", title: "Work", source: "Google", color: 0x3F7FBF)
    private var on: CalendarMirror.Prefs {
        var prefs = CalendarMirror.Prefs()
        prefs.on = true
        return prefs
    }

    private func event(_ title: String, _ hour: Int, day: Int = 10, in cal: String = "home",
                       series: String? = nil) -> CalendarMirror.Event {
        let start = TestClock.date(2026, 12, day, hour)
        return CalendarMirror.Event(id: (series ?? title) + "|" + String(Int(start.timeIntervalSince1970)),
                                    calendarId: cal, title: title, start: start,
                                    end: TestClock.date(2026, 12, day, hour + 1))
    }

    private func shown(_ events: [CalendarMirror.Event], prefs: CalendarMirror.Prefs, mine: [Item]) -> [String] {
        CalendarMirror.items(events, calendars: [home, work], prefs: prefs, schedules: [], mine: mine,
                             calendar: calendar).map(\.title)
    }

    private func made(_ event: CalendarMirror.Event, everyTime: Bool = false) -> (Item, CalendarMirror.Link) {
        let stand = CalendarMirror.item(for: event, area: nil, calendar: calendar)
        return CalendarMirror.plan(from: event, item: stand, everyTime: everyTime)
    }

    func testMovingThePlanKeepsTheCalendarCopyHidden() {
        var dentist = event("Dentist", 15)
        dentist.alertMinutes = [30]
        dentist.notes = "Bring insurance card"
        var (plan, link) = made(dentist)
        XCTAssertEqual(plan.note, "Bring insurance card")
        XCTAssertEqual(plan.reminders?.minutesBefore, [30])
        var prefs = on
        prefs.links = [link]
        plan.startAt = TestClock.date(2026, 12, 11, 9)  // moved in wait.
        XCTAssertTrue(shown([dentist], prefs: prefs, mine: [plan]).isEmpty)
        // The plan deleted: the calendar copy shows again.
        plan.deletedAt = TestClock.now
        XCTAssertEqual(shown([dentist], prefs: prefs, mine: [plan]), ["Dentist"])
        _ = link
    }

    func testRepeatingJustThisOneOrEveryTime() {
        var therapy = event("Therapy", 16, day: 10, series: "t")
        therapy.repeats = true
        therapy.repeatRule = RepeatRule(unit: .week)
        var next = event("Therapy", 16, day: 17, series: "t")
        next.repeats = true
        let (one, oneLink) = made(therapy)
        var prefs = on
        prefs.links = [oneLink]
        XCTAssertNil(one.repeatRule)
        XCTAssertEqual(shown([therapy, next], prefs: prefs, mine: [one]), ["Therapy"])  // only next week shows
        let (all, allLink) = made(therapy, everyTime: true)
        XCTAssertEqual(all.repeatRule, RepeatRule(unit: .week))
        prefs.links = [allLink]
        XCTAssertTrue(shown([therapy, next], prefs: prefs, mine: [all]).isEmpty)
    }

    func testChangedAndRemovedInTheCalendar() {
        let dentist = event("Dentist", 15)
        let (plan, link) = made(dentist)
        var prefs = on
        prefs.links = [link]
        let until = TestClock.date(2026, 12, 30, 0)
        func changes(_ events: [CalendarMirror.Event]) -> [CalendarMirror.Change] {
            CalendarMirror.changes(events, calendars: [home, work], prefs: prefs, mine: [plan], now: TestClock.now,
                                   readUntil: until)
        }
        XCTAssertTrue(changes([dentist]).isEmpty)
        // Moved to 4 PM in the calendar (same event, so the same series key).
        let moved = event("Dentist", 16, series: "Dentist")
        guard case .changed(_, let now)? = changes([moved]).first else { return XCTFail("no change") }
        XCTAssertEqual(now.start, TestClock.date(2026, 12, 10, 16))
        let updated = CalendarMirror.updated(plan, to: moved)
        XCTAssertEqual(updated.startAt, TestClock.date(2026, 12, 10, 16))
        prefs.links = [CalendarMirror.refreshed(link, to: moved)]
        XCTAssertTrue(changes([moved]).isEmpty)  // after Update or Keep mine: asked once
        // Gone from the calendar.
        XCTAssertEqual(changes([]).count, 1)
        if case .removed? = changes([]).first {} else { XCTFail("not removed") }
    }

    func testSameEventInTwoCalendarsShowsOnce() {
        let google = event("Dinner with Jenny", 19, in: "work")
        let icloud = event("Dinner with Jenny", 19, in: "home")
        XCTAssertEqual(shown([icloud, google], prefs: on, mine: []), ["Dinner with Jenny"])
        // Different times: both.
        XCTAssertEqual(shown([icloud, event("Dinner with Jenny", 20, in: "work")], prefs: on, mine: []).count, 2)
    }

    func testASharedPlanHidesTheCalendarCopy() {
        // A friend's shared plan is a normal plan of mine, so the same rule hides the calendar copy.
        var shared = Item(title: "Dinner with Jenny")
        shared.kind = .plan
        shared.timePrecision = .exact
        shared.startAt = TestClock.date(2026, 12, 10, 19)
        XCTAssertTrue(shown([event("Dinner with Jenny", 19)], prefs: on, mine: [shared]).isEmpty)
    }

    func testGoneWorkCalendar() {
        var prefs = on
        prefs.usedAs = ["shifts": "s1"]
        XCTAssertEqual(CalendarMirror.lostSchedules(calendars: [home, work], prefs: prefs), ["shifts"])
        XCTAssertTrue(CalendarMirror.lostSchedules(calendars: [], prefs: prefs).isEmpty)  // can't tell: nothing read
    }
}
