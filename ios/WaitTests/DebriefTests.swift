import XCTest
@testable import Wait

final class DebriefTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testOnlyOfferedInTheEvening() {
        XCTAssertNil(Debrief.eveningKey(TestClock.date(2026, 12, 9, 10), calendar: calendar))
        XCTAssertNil(Debrief.eveningKey(TestClock.date(2026, 12, 9, 17, 59), calendar: calendar))
        XCTAssertEqual(Debrief.eveningKey(TestClock.date(2026, 12, 9, 18), calendar: calendar), "2026-12-09")
        XCTAssertEqual(Debrief.eveningKey(TestClock.date(2026, 12, 9, 23, 30), calendar: calendar), "2026-12-09")
    }

    func testJustAfterMidnightIsStillLastNight() {
        XCTAssertEqual(Debrief.eveningKey(TestClock.date(2026, 12, 10, 1), calendar: calendar), "2026-12-09")
        XCTAssertNil(Debrief.eveningKey(TestClock.date(2026, 12, 10, 3), calendar: calendar))
    }

    func testGoneOnceHandledTonightBackTomorrow() {
        let tonight = TestClock.date(2026, 12, 9, 20)
        XCTAssertTrue(Debrief.offers(now: tonight, handled: nil, calendar: calendar))
        XCTAssertTrue(Debrief.offers(now: tonight, handled: "2026-12-08", calendar: calendar))
        XCTAssertFalse(Debrief.offers(now: tonight, handled: "2026-12-09", calendar: calendar))
        XCTAssertFalse(Debrief.offers(now: TestClock.date(2026, 12, 10, 0, 30), handled: "2026-12-09", calendar: calendar))
        XCTAssertTrue(Debrief.offers(now: TestClock.date(2026, 12, 10, 19), handled: "2026-12-09", calendar: calendar))
    }

    func testMarkHandledRemembersTonight() {
        let defaults = UserDefaults(suiteName: "DebriefTests")!
        defaults.removePersistentDomain(forName: "DebriefTests")
        Debrief.markHandled(now: TestClock.date(2026, 12, 10, 1), defaults: defaults, calendar: calendar)
        XCTAssertEqual(defaults.string(forKey: Debrief.storageKey), "2026-12-09")

        // During the day there's nothing to mark.
        defaults.removePersistentDomain(forName: "DebriefTests")
        Debrief.markHandled(now: TestClock.date(2026, 12, 10, 12), defaults: defaults, calendar: calendar)
        XCTAssertNil(defaults.string(forKey: Debrief.storageKey))
    }

    func testDebriefModeIsSentToTheBackend() throws {
        let data = try JSONEncoder().encode(CaptureService.Mode.debrief)
        XCTAssertEqual(String(data: data, encoding: .utf8), "\"debrief\"")
    }
}
