import XCTest
@testable import Wait

/// "Let me check" (56.1): one day in a card, then an answer that's only words.
final class LetMeCheckTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()
    private func at(_ key: String, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Habits.date(fromKey: key, calendar: calendar)!)!
    }

    func testSaturdayAroundWorkAndDinner() {
        // Monday 2026-12-07, 9 AM. Saturday the 12th: work 8–3, dinner at 7:30.
        let work = Schedule(name: "Work", week: [.init(weekday: 7, start: 8 * 60, end: 15 * 60)])
        var dinner = Item(title: "Dinner with Ale", kind: .plan)
        dinner.startAt = at("2026-12-12", 19, 30)
        dinner.endAt = at("2026-12-12", 21, 30)
        dinner.timePrecision = .exact
        var package = Item(title: "Return the package")
        package.dueAt = at("2026-12-12", 12)
        let day = LetMeCheck.check(at("2026-12-12", 0), items: [dinner, package], schedules: [work], phone: [],
                                   now: at("2026-12-07", 9), calendar: calendar)
        XCTAssertEqual(day.lines.map(\.emoji), ["💼", "✅", "📅"])
        XCTAssertEqual(day.lines.last?.detail, "Plan")
        XCTAssertEqual(day.lines.last?.title, "Dinner with Ale · 7:30 PM")
        XCTAssertEqual(day.free.map { [$0.start, $0.end] }, [[at("2026-12-12", 15), at("2026-12-12", 19, 30)]])
        XCTAssertEqual(day.headline, "Free 3 – 7:30 PM")
    }

    func testHeadlines() {
        let now = at("2026-12-07", 9)
        let day = at("2026-12-12", 0)
        XCTAssertEqual(LetMeCheck.headline([], day: day, now: now, calendar: calendar), "Busy all day")
        let all = FreeTime.Block(start: at("2026-12-12", 8), end: at("2026-12-12", 22))
        XCTAssertEqual(LetMeCheck.headline([all], day: day, now: now, calendar: calendar), "Free all day")
        let after = FreeTime.Block(start: at("2026-12-12", 15), end: at("2026-12-12", 22))
        XCTAssertEqual(LetMeCheck.headline([after], day: day, now: now, calendar: calendar), "Free after 3")
        let morning = FreeTime.Block(start: at("2026-12-12", 8), end: at("2026-12-12", 11))
        XCTAssertEqual(LetMeCheck.headline([morning, after], day: day, now: now, calendar: calendar), "Free 2 times")
    }

    func testAnswersAreOnlyWords() {
        let now = at("2026-12-07", 9)
        let saturday = at("2026-12-12", 0)
        let free = FreeTime.Block(start: at("2026-12-12", 15), end: at("2026-12-12", 19))
        XCTAssertEqual(LetMeCheck.message(.free(free), day: saturday, now: now, calendar: calendar), "I'm free Saturday 3 – 7 PM! 🙂")
        XCTAssertEqual(LetMeCheck.message(.maybe, day: saturday, now: now, calendar: calendar), "Maybe! Let me get back to you about Saturday.")
        XCTAssertEqual(LetMeCheck.message(.cant, day: at("2026-12-08", 0), now: now, calendar: calendar), "Can't tomorrow, sorry!")
        let sunday = FreeTime.Block(start: at("2026-12-13", 14), end: at("2026-12-13", 18))
        XCTAssertEqual(LetMeCheck.message(.another(sunday), day: saturday, now: now, calendar: calendar),
                       "Can't Saturday, but I'm free Sunday 2 – 6 PM. Does that work?")
        XCTAssertEqual(LetMeCheck.message(.another(nil), day: now, now: now, calendar: calendar),
                       "Can't today. What other day works for you?")
    }

    func testDaysAreTheComingWeek() {
        let days = LetMeCheck.days(now: at("2026-12-07", 9), calendar: calendar)
        XCTAssertEqual(days.count, FreeTime.days)
        XCTAssertEqual(LetMeCheck.chip(days[0], now: at("2026-12-07", 9), calendar: calendar), "Today")
        XCTAssertEqual(LetMeCheck.chip(days[1], now: at("2026-12-07", 9), calendar: calendar), "Tomorrow")
    }
}
