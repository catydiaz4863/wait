import XCTest
@testable import Wait

/// Part 1 notification fixes: N4 (say hi before reminders run out), N7 (no banner over
/// what I'm looking at) and N9 (swiping away means Later).
final class QuietPushesTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testWaitSaysHiTheEveningBeforeRemindersRunOut() throws {
        let notes = NotificationPlanner.plan(items: [], now: TestClock.now, calendar: calendar, sayHi: true)
        let hi = try XCTUnwrap(notes.first { $0.kind == .comeBack })
        XCTAssertEqual(hi.id, NotificationPlanner.comeBackID)
        let rules = NotificationRules.standard
        let day = calendar.date(byAdding: .day, value: rules.daysAhead - 1, to: calendar.startOfDay(for: TestClock.now))!
        XCTAssertEqual(hi.fireDate, calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: day))
        XCTAssertTrue(hi.body.contains("talk about your week"))
    }

    func testTheHiIsOnlyPlannedWhenAsked_AndAlwaysFitsUnderTheLimit() {
        XCTAssertTrue(NotificationPlanner.plan(items: [], now: TestClock.now, calendar: calendar).isEmpty)
        let many = (0..<120).map { index -> Item in
            var item = Item(title: "Thing \(index)")
            item.timePrecision = .exact
            item.startAt = TestClock.now.addingTimeInterval(Double(index + 1) * 3600)
            return item
        }
        let notes = NotificationPlanner.plan(items: many, now: TestClock.now, calendar: calendar, sayHi: true)
        XCTAssertLessThanOrEqual(notes.count, NotificationRules.standard.maxPending)
        XCTAssertEqual(notes.filter { $0.kind == .comeBack }.count, 1)
    }

    func testSwipingAwayMeansLaterOnlyForCheckIns() {
        XCTAssertTrue(NotificationManager.laterWhenSwiped.contains(.checkIn))
        XCTAssertTrue(NotificationManager.laterWhenSwiped.contains(.resurface))
        XCTAssertFalse(NotificationManager.laterWhenSwiped.contains(.reminder))
        XCTAssertFalse(NotificationManager.laterWhenSwiped.contains(.due))
    }

    @MainActor
    func testNoBannerOverWhatImLookingAt() {
        let router = AppRouter.shared
        let before = router.openPlan
        defer { router.openPlan = before }
        router.openPlan = OpenPlan(id: "brunch")
        XCTAssertTrue(NotificationManager.isOnScreen(["source": "friends", "groupId": "brunch"]))
        XCTAssertFalse(NotificationManager.isOnScreen(["source": "friends", "groupId": "posada"]))
        router.openPlan = nil
        XCTAssertFalse(NotificationManager.isOnScreen(["source": "friends", "groupId": "brunch"]))
    }
}
