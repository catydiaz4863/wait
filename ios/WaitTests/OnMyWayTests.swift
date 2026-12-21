import XCTest
@testable import Wait

/// 45: "On my way" on a plan with others.
@MainActor
final class OnMyWayTests: XCTestCase {
    /// 7 PM Chicago on Sat Dec 19.
    private let start = ISO8601DateFormatter().date(from: "2026-12-20T01:00:00Z")!

    private func person(_ id: String, _ name: String, _ rsvp: String?, onTheWay: Bool = false) -> [String: Any] {
        var out: [String: Any] = ["id": "a:\(id)", "accountId": id, "name": name, "guest": false, "host": false,
                                  "voted": true, "onTheWay": onTheWay]
        if let rsvp { out["rsvp"] = rsvp }
        return out
    }

    private func plan(rsvp: String? = "yes", time: String? = "19:00", people: [[String: Any]]? = nil) throws -> SharedPlan {
        var final: [String: Any] = ["day": ["label": "Sat 19", "value": "2026-12-19"]]
        if let time { final["time"] = ["label": "7 PM", "value": time] }
        var me: [String: Any] = ["askedAddress": false, "canSeeAddress": false, "votes": [String: Any]()]
        if let rsvp { me["rsvp"] = rsvp }
        let json: [String: Any] = [
            "id": "p1", "title": "Dinner", "emoji": "🍝", "mode": "rsvp", "advance": "auto", "state": "decided",
            "round": 0, "rounds": 0, "startsAt": "2026-12-01T00:00:00.000Z",
            "expected": 4, "tz": "America/Chicago", "host": ["id": "cat", "name": "Cat"], "isHost": false,
            "questions": [Any](), "final": final,
            "people": people ?? [person("cat", "Cat", "yes", onTheWay: true), person("angel", "Angel", rsvp)],
            "me": me,
        ]
        return try JSONDecoder().decode(SharedPlan.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testTheButtonShowsFromAnHourBeforeIfImGoing() throws {
        let dinner = try plan()
        XCTAssertFalse(dinner.showsOnMyWay(me: "angel", now: start.addingTimeInterval(-3601)))
        XCTAssertTrue(dinner.showsOnMyWay(me: "angel", now: start.addingTimeInterval(-3600)))
        XCTAssertTrue(dinner.showsOnMyWay(me: "angel", now: start.addingTimeInterval(-60)))
        XCTAssertFalse(dinner.showsOnMyWay(me: "angel", now: start))
        // Maybe, can't go, all day, or nobody else going: no button.
        XCTAssertFalse(try plan(rsvp: "maybe").showsOnMyWay(me: "angel", now: start.addingTimeInterval(-60)))
        XCTAssertFalse(try plan(rsvp: "no").showsOnMyWay(me: "angel", now: start.addingTimeInterval(-60)))
        XCTAssertFalse(try plan(time: nil).showsOnMyWay(me: "angel", now: start.addingTimeInterval(-60)))
        let alone = try plan(people: [person("angel", "Angel", "yes")])
        XCTAssertFalse(alone.showsOnMyWay(me: "angel", now: start.addingTimeInterval(-60)))
    }

    func testOnTheWayGoesAwayOnceItStarts() throws {
        let dinner = try plan()
        let cat = try XCTUnwrap(dinner.people.first)
        XCTAssertTrue(dinner.isOnTheWay(cat, now: start.addingTimeInterval(-60)))
        XCTAssertFalse(dinner.isOnTheWay(cat, now: start))
        XCTAssertFalse(dinner.isOnTheWay(dinner.people[1], now: start.addingTimeInterval(-60)))
    }

    func testAnOldServerWithoutItStillReads() throws {
        var old = person("sam", "Sam", "yes")
        old.removeValue(forKey: "onTheWay")
        let dinner = try plan(people: [old])
        XCTAssertNil(dinner.people.first?.onTheWay)
    }

    func testPlansWithOthersOnlyGetOnMyWayAndCantGo() {
        var shared = Item(title: "Dinner 🍝")
        shared.id = PlanCalendar.prefix("p1") + "abcd1234"
        shared.kind = .plan
        var mine = Item(title: "Dentist")
        mine.kind = .plan
        XCTAssertEqual(NotificationCategory.before(shared), .sharedPlan)
        XCTAssertEqual(NotificationCategory.before(mine), .reminder)
        XCTAssertTrue(WaitCardButtons.isShared(shared.id))
        XCTAssertFalse(WaitCardButtons.isShared(mine.id))
    }

    func testNames() {
        XCTAssertEqual(PlanText.names([]), "the others")
        XCTAssertEqual(PlanText.names(["Angel"]), "Angel")
        XCTAssertEqual(PlanText.names(["Angel", "Sam"]), "Angel and Sam")
        XCTAssertEqual(PlanText.names(["Angel", "Sam", "Maya"]), "Angel, Sam and Maya")
    }
}
