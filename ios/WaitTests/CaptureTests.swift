import XCTest
@testable import Wait

final class CaptureTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func captured(
        _ title: String, kind: String = "task", precision: String = "none",
        date: String = "", time: String = "", endDate: String = "", endTime: String = "",
        partOfDay: String = "", firmness: String = "flexible", waitingOn: String = ""
    ) -> CapturedItem {
        CapturedItem(
            title: title, kind: kind, importance: "nice", firmness: firmness, precision: precision,
            date: date, time: time, endDate: endDate, endTime: endTime, partOfDay: partOfDay,
            waitingOn: waitingOn, note: "")
    }

    private func map(_ item: CapturedItem) -> Item? {
        CaptureMapper.item(from: item, calendar: calendar)
    }

    func testExactTimeWithEnd() {
        let item = map(captured("Pole workshops", kind: "plan", precision: "exact",
                                date: "2026-12-10", time: "19:00", endTime: "20:30"))
        XCTAssertEqual(item?.kind, .plan)
        XCTAssertEqual(item?.timePrecision, .exact)
        XCTAssertEqual(item?.startAt, TestClock.date(2026, 12, 10, 19))
        XCTAssertEqual(item?.endAt, TestClock.date(2026, 12, 10, 20, 30))
    }

    func testEndPastMidnightRollsOver() {
        let item = map(captured("Party", kind: "plan", precision: "exact",
                                date: "2026-12-10", time: "22:00", endTime: "01:00"))
        XCTAssertEqual(item?.endAt, TestClock.date(2026, 12, 11, 1))
    }

    func testDayPartOfDayAndRange() {
        XCTAssertEqual(map(captured("Ballet", precision: "day", date: "2026-12-12"))?.startAt, TestClock.day(12))

        let tonight = map(captured("Call mom", precision: "partOfDay", date: "2026-12-09", partOfDay: "evening"))
        XCTAssertEqual(tonight?.timePrecision, .partOfDay)
        XCTAssertEqual(tonight?.partOfDay, .evening)

        let trip = map(captured("Mexico", kind: "plan", precision: "range", date: "2026-12-20", endDate: "2026-12-27",
                                firmness: "locked"))
        XCTAssertEqual(trip?.timePrecision, .range)
        XCTAssertEqual(trip?.endAt, TestClock.day(27))
        XCTAssertEqual(trip?.firmness, .locked)
    }

    func testBadOrMissingTimesFallBackGently() {
        XCTAssertEqual(map(captured("Gym", precision: "exact", date: "2026-12-09", time: "6pm"))?.timePrecision, .day)
        XCTAssertEqual(map(captured("Clothes", precision: "day", date: ""))?.timePrecision, TimePrecision.none)
        XCTAssertNil(map(captured("   ")))
    }

    func testLoopsWaitAndOnlyPlansKeepFirmness() {
        let loop = map(captured("Photoshoot date", kind: "loop", waitingOn: "Hannah"))
        XCTAssertEqual(loop?.status, .waiting)
        XCTAssertEqual(loop?.waitingOn, "Hannah")

        XCTAssertEqual(map(captured("Rent", kind: "recurring", firmness: "locked"))?.firmness, .flexible)
        XCTAssertEqual(map(captured("Thing", kind: "weird"))?.kind, .task)
    }

    func testSensitiveCheck() {
        XCTAssertTrue(SensitiveCheck.looksSensitive("got my lab results back, call the doctor"))
        XCTAssertTrue(SensitiveCheck.looksSensitive("bank routing number is 1234"))
        XCTAssertFalse(SensitiveCheck.looksSensitive("dentist tomorrow at 3"))
    }
}
