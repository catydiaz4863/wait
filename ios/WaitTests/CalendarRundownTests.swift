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

    private func plan(_ phone: [Item], reminders: [String: [Int]] = [:]) -> [PlannedNotification] {
        NotificationPlanner.plan(items: [], now: now, calendar: calendar, phone: phone, phoneReminders: reminders)
    }

    func testRundownIncludesCalendarEvents() {
        let briefs = plan([event("Team sync", hour: 14, day: 10)]).filter { $0.kind == .brief }
        XCTAssertEqual(briefs.count, 1)
        XCTAssertTrue(briefs[0].body.contains("Team sync"))
    }

    func testRemindersOnlyForCalendarsSetToWait() {
        let sync = event("Team sync", hour: 14)
        let dentist = event("Dentist", hour: 16)
        let reminders = plan([sync, dentist], reminders: [sync.id: []]).filter { $0.kind == .reminder }
        XCTAssertEqual(reminders.map(\.title), ["Team sync"])
        XCTAssertEqual(reminders.first?.fireDate, TestClock.date(2026, 12, 9, 13, 30))
        XCTAssertNil(reminders.first?.itemID)
    }

    func testUsesTheEventsOwnAlertTimes() {
        let dentist = event("Dentist", hour: 16)
        let reminders = plan([dentist], reminders: [dentist.id: [60, 10]]).filter { $0.kind == .reminder }
        XCTAssertEqual(reminders.map(\.fireDate), [TestClock.date(2026, 12, 9, 15), TestClock.date(2026, 12, 9, 15, 50)])
    }

    func testRingsInQuietHoursForARealEvent() {
        // A 6:15 AM shift tomorrow: its 5:45 alert is inside quiet hours, and still comes.
        let shift = event("Shift", hour: 6, day: 10)
        var early = shift
        early.startAt = TestClock.date(2026, 12, 10, 6, 15)
        let reminders = plan([early], reminders: [early.id: [30]]).filter { $0.kind == .reminder }
        XCTAssertEqual(reminders.map(\.fireDate), [TestClock.date(2026, 12, 10, 5, 45)])
    }

    func testNeverAskedIfItHappened() {
        let sync = event("Team sync", hour: 14)
        XCTAssertTrue(plan([sync], reminders: [sync.id: []]).allSatisfy { $0.kind != .checkIn })
    }

    func testPastEventsGetNoReminder() {
        let early = event("Standup", hour: 9)
        XCTAssertTrue(plan([early], reminders: [early.id: []]).filter { $0.kind == .reminder }.isEmpty)
    }
}
