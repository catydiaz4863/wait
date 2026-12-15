import XCTest
@testable import Wait

/// Calendar events in the morning rundown and wait. reminders. Now = Wed Dec 9 2026, 10:00.
final class CalendarRundownTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func event(_ title: String, hour: Int, day: Int = 9) -> Item {
        let phone = CalendarMirror.Event(id: "\(title)-\(day)", calendarId: "work", title: title,
                                         start: TestClock.date(2026, 12, day, hour),
                                         end: TestClock.date(2026, 12, day, hour + 1))
        return CalendarMirror.item(for: phone, area: nil, calendar: calendar)
    }

    private func plan(_ phone: [Item], reminders: Set<String> = []) -> [PlannedNotification] {
        NotificationPlanner.plan(items: [], now: now, calendar: calendar, phone: phone, phoneReminders: reminders)
    }

    func testRundownIncludesCalendarEvents() {
        let briefs = plan([event("Team sync", hour: 14, day: 10)]).filter { $0.kind == .brief }
        XCTAssertEqual(briefs.count, 1)
        XCTAssertTrue(briefs[0].body.contains("Team sync"))
    }

    func testRemindersOnlyForEventsWithoutTheirOwnAlert() {
        let sync = event("Team sync", hour: 14)
        let dentist = event("Dentist", hour: 16)
        let reminders = plan([sync, dentist], reminders: [sync.id]).filter { $0.kind == .reminder }
        XCTAssertEqual(reminders.map(\.title), ["Team sync"])
        XCTAssertEqual(reminders.first?.fireDate, TestClock.date(2026, 12, 9, 13, 30))
        XCTAssertNil(reminders.first?.itemID)
    }

    func testNeverAskedIfItHappened() {
        let sync = event("Team sync", hour: 14)
        XCTAssertTrue(plan([sync], reminders: [sync.id]).allSatisfy { $0.kind != .checkIn })
    }

    func testPastEventsGetNoReminder() {
        let early = event("Standup", hour: 9)
        XCTAssertTrue(plan([early], reminders: [early.id]).filter { $0.kind == .reminder }.isEmpty)
    }
}
