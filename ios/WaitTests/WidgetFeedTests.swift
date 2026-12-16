import XCTest
@testable import Wait

/// What the home and lock screen widgets show.
final class WidgetFeedTests: XCTestCase {
    private let calendar = TestClock.calendar
    private var now: Date { TestClock.now }  // Wed Dec 9, 10:00

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 9) -> Date { TestClock.date(2026, 12, day, hour, minute) }

    private func timed(_ title: String, hour: Int, day: Int = 9, kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = at(hour, day: day)
        return item
    }

    private func snapshot(_ items: [Item], schedules: [Schedule] = []) -> WaitWidgetData.Snapshot {
        WidgetFeed.snapshot(items: items, schedules: schedules, now: now, accent: 0x9D5F6B, calendar: calendar)
    }

    func testNextUpIsTheSoonestThingWithATime() {
        var dentist = timed("Dentist", hour: 14)
        dentist.location = "Smile Dental"
        let nails = timed("Nails", hour: 17)
        let breakfast = timed("Breakfast", hour: 8)  // already over
        let laundry = TestClock.on(9, "Laundry")  // no time
        let snap = snapshot([nails, dentist, breakfast, laundry])

        let next = WaitWidgetData.next(snap, at: now)
        XCTAssertEqual(next.map(\.title), ["Dentist", "Nails"])
        XCTAssertEqual(next.first?.place, "Smile Dental")
        // At 3:30 the dentist is over: nails is next.
        XCTAssertEqual(WaitWidgetData.next(snap, at: at(15, 30)).first?.title, "Nails")
    }

    func testTodayCountsWhatsLeftAndWhatsDone() {
        var gym = Item(title: "Gym")
        gym.status = .done
        gym.completedAt = at(9)
        let snap = snapshot([gym, timed("Dentist", hour: 14), TestClock.on(9, "Laundry")])
        let today = WaitWidgetData.today(snap, at: now, calendar: calendar)
        XCTAssertEqual(today.left, 2)
        XCTAssertEqual(today.done, 1)
    }

    func testAgendaPutsShiftsOnTopThenTimesThenAnytime() {
        let work = Schedule(name: "Hospital", week: [.init(weekday: 4, start: 7 * 60, end: 19 * 60)])  // Wednesdays
        let snap = snapshot([TestClock.on(9, "Laundry"), timed("Dentist", hour: 14), timed("Dr. visit", hour: 11, day: 10)],
                            schedules: [work])
        let days = WaitWidgetData.agenda(snap, at: at(6), days: 4, calendar: calendar)
        XCTAssertEqual(days.first?.entries.map(\.title), ["Hospital", "Dentist", "Laundry"])
        XCTAssertEqual(days.dropFirst().first?.entries.map(\.title), ["Dr. visit"])
        XCTAssertEqual(WaitWidgetData.agenda(snap, at: at(6), days: 1, calendar: calendar).count, 1, "just today")
    }

    func testWeekGlanceStartsMonday() {
        let snap = snapshot([timed("Dentist", hour: 14), timed("Concert", hour: 20, day: 10),
                             timed("Dishes", hour: 15, day: 10, kind: .task)])
        let week = WaitWidgetData.week(snap, at: now, calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertTrue(calendar.isDate(week[0].day, inSameDayAs: TestClock.day(7)))  // Mon Dec 7
        XCTAssertEqual(week[2].plans, 1)  // Wed
        XCTAssertEqual(week[3].plans, 1)  // Thu
        XCTAssertEqual(week[3].todos, 1)
    }

    func testRedrawsAtEachStartAndMidnight() {
        let snap = snapshot([timed("Dentist", hour: 14)])
        let times = WaitWidgetData.refreshTimes(snap, after: now, calendar: calendar)
        XCTAssertTrue(times.contains(at(14)))
        XCTAssertTrue(times.contains(TestClock.day(10)))
    }
}
