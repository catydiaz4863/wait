import XCTest
@testable import Wait

@MainActor
final class SharedPlansTests: XCTestCase {
    private func plan(state: String = "decided", rsvp: String? = "yes", time: String? = "19:00",
                      address: String? = nil) throws -> SharedPlan {
        var final: [String: Any] = ["day": ["label": "Sat 19", "value": "2026-12-19"]]
        if let time { final["time"] = ["label": "7 PM", "value": time] }
        var me: [String: Any] = ["askedAddress": false, "canSeeAddress": address != nil, "votes": [String: Any]()]
        if let rsvp { me["rsvp"] = rsvp }
        var json: [String: Any] = [
            "id": "p1", "title": "Posada", "emoji": "🎄", "mode": "rounds", "advance": "auto", "state": state,
            "round": 2, "rounds": 2, "startsAt": "2026-12-01T00:00:00.000Z", "endsAt": "2026-12-08T00:00:00.000Z",
            "expected": 10, "tz": "America/Chicago", "host": ["id": "a-cat", "name": "Cat"], "isHost": false,
            "questions": [Any](), "final": final, "people": [Any](), "area": "East Austin", "me": me,
        ]
        if let address { json["address"] = address }
        let data = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(SharedPlan.self, from: data)
    }

    func testTheStartIsInTheHostsTimeZone() throws {
        let start = try XCTUnwrap(plan().start)
        XCTAssertFalse(start.allDay)
        XCTAssertEqual(start.date, ISO8601DateFormatter().date(from: "2026-12-20T01:00:00Z"))
        XCTAssertEqual(try plan(time: nil).start?.allDay, true)
    }

    func testGoingPutsItOnMyCalendarOnce() throws {
        let posada = try plan(address: "12 Elm St")
        let steps = PlanCalendar.steps([posada], items: [], made: [])
        guard case .make(let item) = steps.first, steps.count == 1 else { return XCTFail("expected a new plan") }
        XCTAssertTrue(item.id.hasPrefix("shared-p1-"))
        XCTAssertEqual(item.title, "Posada 🎄")
        XCTAssertEqual(item.kind, .plan)
        XCTAssertEqual(item.timePrecision, .exact)
        XCTAssertEqual(item.endAt, item.startAt?.addingTimeInterval(PlanCalendar.length))
        XCTAssertEqual(item.location, "12 Elm St")
        XCTAssertEqual(item.note, "Cat's occasion 🎊")
        // There already: nothing. Deleted by me: stays deleted.
        XCTAssertEqual(PlanCalendar.steps([posada], items: [item], made: ["shared-p1-"]), [])
        XCTAssertEqual(PlanCalendar.steps([posada], items: [], made: ["shared-p1-"]), [])
    }

    func testSayingNoTakesItOffIfIdRatherNotKeepIt() throws {
        guard case .make(let item) = PlanCalendar.steps([try plan()], items: [], made: []).first else { return XCTFail() }
        let no = try plan(rsvp: "no")
        XCTAssertEqual(PlanCalendar.steps([no], items: [item], made: ["shared-p1-"], keepCantGo: false), [.remove(item.id)])
        XCTAssertEqual(PlanCalendar.steps([no], items: [], made: ["shared-p1-"], keepCantGo: false), [.forget("shared-p1-")])
        XCTAssertEqual(PlanCalendar.steps([try plan(state: "cancelled")], items: [item], made: ["shared-p1-"]), [.remove(item.id)])
    }

    func testCantGoStaysCrossedOut() throws {
        guard case .make(let item) = PlanCalendar.steps([try plan()], items: [], made: []).first else { return XCTFail() }
        guard case .update(let crossed) = PlanCalendar.steps([try plan(rsvp: "no")], items: [item], made: ["shared-p1-"]).first
        else { return XCTFail("expected it crossed out") }
        XCTAssertEqual(crossed.status, .dropped)
        XCTAssertEqual(crossed.crossedOut, true)
        XCTAssertTrue(crossed.showsOnCalendar)
        // Going after all: back on.
        guard case .update(let back) = PlanCalendar.steps([try plan()], items: [crossed], made: ["shared-p1-"]).first
        else { return XCTFail("expected it back") }
        XCTAssertEqual(back.status, .open)
        XCTAssertNil(back.crossedOut)
        // Can't go before it was ever on: it shows up crossed out.
        guard case .make(let fresh) = PlanCalendar.steps([try plan(rsvp: "no")], items: [], made: []).first
        else { return XCTFail("expected a crossed-out plan") }
        XCTAssertEqual(fresh.crossedOut, true)
        // Cancelled: gone, even crossed out.
        XCTAssertEqual(PlanCalendar.steps([try plan(state: "cancelled")], items: [crossed], made: ["shared-p1-"]), [.remove(crossed.id)])
    }

    func testMaybeIsAMaybePlanAndNoAnswerIsNotOnTheCalendarYet() throws {
        guard case .make(let maybe) = PlanCalendar.steps([try plan(rsvp: "maybe")], items: [], made: []).first
        else { return XCTFail("expected a maybe") }
        XCTAssertEqual(maybe.firmness, .tentative)
        XCTAssertEqual(PlanCalendar.steps([try plan(rsvp: nil)], items: [], made: []), [])
        guard case .update(let going) = PlanCalendar.steps([try plan()], items: [maybe], made: ["shared-p1-"]).first
        else { return XCTFail("expected going") }
        XCTAssertEqual(going.firmness, .locked)
    }

    func testAMovedPlanMovesOnMyCalendar() throws {
        guard case .make(let item) = PlanCalendar.steps([try plan()], items: [], made: []).first else { return XCTFail() }
        let steps = PlanCalendar.steps([try plan(time: "20:30")], items: [item], made: ["shared-p1-"])
        guard case .update(let moved) = steps.first else { return XCTFail("expected an update") }
        XCTAssertEqual(moved.id, item.id)
        XCTAssertEqual(moved.startAt, item.startAt?.addingTimeInterval(90 * 60))
    }

    func testTheDraftBecomesWhatTheServerWants() {
        var draft = SharedPlanDraft.starter
        draft.dayIsSet = false  // a poll, not a set day
        draft.title = "  Posada "
        draft.questions[0].options = [.init(label: "Sat 19", value: "2026-12-19"), .init(label: "Sun 20", value: "2026-12-20")]
        draft.questions[1].options = [.init(label: "7 PM", value: "19:00", voters: ["x"]), .init(label: "8 PM", value: "20:00")]
        draft.invite = ["b", "a"]
        draft.area = " "
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let wire = draft.wire(now: now, timeZone: TimeZone(identifier: "America/Chicago")!)
        XCTAssertTrue(draft.isReady)
        XCTAssertEqual(wire.title, "Posada")
        XCTAssertEqual(wire.mode, "rounds")
        XCTAssertEqual(wire.advance, "auto")
        XCTAssertEqual(wire.tz, "America/Chicago")
        XCTAssertEqual(wire.invite, ["a", "b"])
        XCTAssertNil(wire.area)
        XCTAssertNil(wire.questions[1].options[0].voters)
        XCTAssertEqual(wire.addressMode, "approve")
        XCTAssertEqual(ISO8601DateFormatter.withFraction.date(from: wire.endsAt), now.addingTimeInterval(7 * 86_400))

        draft.inRounds = false
        XCTAssertEqual(draft.wire().mode, "once")
        draft.questions[1].options.removeLast()
        XCTAssertFalse(draft.isReady)
    }

    func testTheRoundsSplitThePollEvenly() {
        var draft = SharedPlanDraft.starter
        draft.length = 6 * 86_400
        let now = Date(timeIntervalSince1970: 0)
        let rounds = draft.rounds(from: now)
        XCTAssertEqual(rounds.count, 2)
        XCTAssertEqual(rounds[0].end, now.addingTimeInterval(3 * 86_400))
        XCTAssertEqual(rounds[1].end, now.addingTimeInterval(6 * 86_400))
        draft.inRounds = false
        XCTAssertEqual(draft.rounds(from: now).count, 1)
    }
}
