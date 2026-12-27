import XCTest
@testable import Wait

/// Habit challenges: days, the board, and which habit logs go to the server.
/// The challenge starts Monday Jan 4 2027; today is Wednesday Jan 13 (week 2).
final class ChallengesTests: XCTestCase {
    private func challenge(checks: [(String, String)] = [], state: String = "on", week: Int? = 1,
                           today: String = "2027-01-13", mode: String = "goal",
                           results: String = "[]", pausedWeek: Int? = nil) throws -> Challenge {
        let checks = checks.map { #"{"who":"\#($0.0)","day":"\#($0.1)","tags":[],"photoId":null,"reactions":[]}"# }
        let json = """
        {"id":"c1","host":"me","title":"Gym","emoji":"🏋️","mode":"\(mode)","weeks":6,"startsOn":"2027-01-04",
         "tz":"America/Chicago","weeklyStake":"Loser buys coffee","finalStake":"Dinner","teamWeeks":0,"photos":true,
         "state":"\(state)","endedAt":null,"week":\(week.map(String.init) ?? "null"),"today":"\(today)",
         "people":[{"id":"me","name":"Cat","status":"in","goal":3,"habit":"h1","pausedWeek":\(pausedWeek.map(String.init) ?? "null")},
                   {"id":"angel","name":"Angel","status":"in","goal":2,"habit":null,"pausedWeek":null},
                   {"id":"sam","name":"Sam","status":"invited","goal":3,"habit":null,"pausedWeek":null}],
         "checks":[\(checks.joined(separator: ","))],"results":\(results),"keptPhotos":[],"canSeePhotos":"all","nudgesLeft":3}
        """
        return try JSONDecoder().decode(Challenge.self, from: Data(json.utf8))
    }

    // MARK: - Days

    func testDaysCountOnAPlainCalendar() {
        XCTAssertEqual(ChallengeDays.add("2027-01-04", 7), "2027-01-11")
        XCTAssertEqual(ChallengeDays.add("2027-03-13", 1), "2027-03-14")  // daylight saving doesn't move it
        XCTAssertEqual(ChallengeDays.add("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(ChallengeDays.monday(of: "2027-01-10"), "2027-01-04")  // Sunday → its Monday
        XCTAssertEqual(ChallengeDays.monday(of: "2027-01-04"), "2027-01-04")
        XCTAssertEqual(ChallengeDays.letter("2027-01-06"), "W")
    }

    func testTodayIsWhereTheHostIs() {
        // 3 AM UTC Jan 5 is still Jan 4 in Chicago.
        let now = Date(timeIntervalSince1970: 1_799_118_000)  // 2027-01-05 03:00 UTC
        XCTAssertEqual(ChallengeDays.key(now, timeZone: TimeZone(identifier: "UTC")!), "2027-01-05")
        XCTAssertEqual(ChallengeDays.key(now, timeZone: TimeZone(identifier: "America/Chicago")!), "2027-01-04")
    }

    func testStartsThisMondayOrNext() {
        let wednesday = Date(timeIntervalSince1970: 1_799_265_600)  // Wed 2027-01-06, 2 PM in Chicago
        let tz = TimeZone(identifier: "America/Chicago")!
        var draft = ChallengeDraft()
        draft.startsNextWeek = false
        XCTAssertEqual(draft.startsOn(now: wednesday, timeZone: tz), "2027-01-04")
        draft.startsNextWeek = true
        XCTAssertEqual(draft.startsOn(now: wednesday, timeZone: tz), "2027-01-11")
    }

    func testDraftSendsWhatTheServerWants() {
        var draft = ChallengeDraft()
        draft.title = "  Read  "
        draft.mode = .team
        draft.weeks = 4
        draft.teamWeeks = 6
        draft.habitId = "h1"
        draft.invite = ["b", "a"]
        let wire = draft.wire(id: "x", now: Date(timeIntervalSince1970: 1_799_330_400), timeZone: TimeZone(identifier: "America/Chicago")!)
        XCTAssertEqual(wire.title, "Read")
        XCTAssertEqual(wire.mode, "team")
        XCTAssertEqual(wire.teamWeeks, 4)  // never more than the weeks
        XCTAssertEqual(wire.habit, "h1")
        XCTAssertEqual(wire.invite, ["a", "b"])
        XCTAssertEqual(wire.tz, "America/Chicago")
        draft.mode = .most
        XCTAssertNil(draft.wire(id: "x", now: Date(), timeZone: .current).teamWeeks)
    }

    // MARK: - The board

    func testDecodesTheServerView() throws {
        let c = try challenge(checks: [("me", "2027-01-11")])
        XCTAssertEqual(c.joined.map(\.id), ["me", "angel"])
        XCTAssertEqual(c.invited.map(\.name), ["Sam"])
        XCTAssertEqual(c.hostName, "Cat")
        XCTAssertEqual(c.whenText, "Week 2 of 6")
        XCTAssertEqual(c.days(ofWeek: 1).first, "2027-01-11")
        XCTAssertEqual(c.days(ofWeek: 1).last, "2027-01-17")
        XCTAssertFalse(c.stillOpen)  // week 1 is over
    }

    func testStandingsGoClosestToOwnGoalFirst() throws {
        // Me 2 of 3, Angel 2 of 2: Angel hit her goal, so she's first in "own goal".
        let c = try challenge(checks: [("me", "2027-01-11"), ("me", "2027-01-12"), ("angel", "2027-01-11"), ("angel", "2027-01-13"),
                                       ("angel", "2027-01-08")])  // last week doesn't count
        let board = c.standings(week: 1)
        XCTAssertEqual(board.map(\.id), ["angel", "me"])
        XCTAssertEqual(board.map(\.done), [2, 2])
        XCTAssertTrue(board[0].hitGoal)
        XCTAssertFalse(board[1].hitGoal)
    }

    func testMostDaysIsJustTheCount() throws {
        let c = try challenge(checks: [("me", "2027-01-11"), ("me", "2027-01-12"), ("me", "2027-01-13"), ("angel", "2027-01-11")], mode: "most")
        XCTAssertEqual(c.standings(week: 1).map(\.id), ["me", "angel"])
    }

    func testPausedGoesLast() throws {
        let c = try challenge(checks: [("me", "2027-01-11"), ("me", "2027-01-12"), ("me", "2027-01-13")], pausedWeek: 1)
        let board = c.standings(week: 1)
        XCTAssertEqual(board.last?.id, "me")
        XCTAssertTrue(board.last?.paused == true)
    }

    func testWinsCountWeeklyResults() throws {
        let results = #"[{"week":0,"final":false,"winners":["angel"],"losers":["me"],"team":false,"settled":[]},"# +
            #"{"week":6,"final":true,"winners":["angel"],"losers":["me"],"team":false,"settled":[]}]"#
        let c = try challenge(results: results)
        XCTAssertEqual(c.wins("angel"), 1)  // the final isn't a week
        XCTAssertEqual(c.wins("me"), 0)
        XCTAssertEqual(c.finalResult?.week, 6)
        XCTAssertEqual(ChallengeText.result(c.results[0], in: c, me: "me"), "Angel took it 🏆")
    }

    func testOweWordsAreKind() throws {
        let c = try challenge(mode: "owe")
        let mine = Challenge.Result(week: 0, final: false, winners: [], losers: ["me"], team: false, settled: [])
        let nobody = Challenge.Result(week: 0, final: false, winners: [], losers: [], team: false, settled: [])
        XCTAssertEqual(ChallengeText.result(mine, in: c, me: "me"), "You owe this one")
        XCTAssertEqual(ChallengeText.result(nobody, in: c, me: "me"), "Everyone hit it 🎉")
    }

    // MARK: - Habit logs go to the challenge

    func testOpenDaysAreLastWeekAndThisWeekUpToToday() throws {
        let c = try challenge()
        let days = ChallengeSync.openDays(c, today: "2027-01-13")
        XCTAssertEqual(days.first, "2027-01-04")
        XCTAssertEqual(days.last, "2027-01-13")
        XCTAssertEqual(days.count, 10)
        // Never before the start.
        XCTAssertEqual(ChallengeSync.openDays(c, today: "2027-01-05"), ["2027-01-04", "2027-01-05"])
        XCTAssertEqual(ChallengeSync.openDays(c, today: "2027-01-01"), [])
        // Never after the last day (Sunday of week 6).
        XCTAssertEqual(ChallengeSync.openDays(c, today: "2027-02-20").last, "2027-02-14")
    }

    func testSendsNewHabitDays() throws {
        let c = try challenge(checks: [("me", "2027-01-11")])
        let changes = ChallengeSync.changes(c, me: "me", habitDays: ["2027-01-11", "2027-01-12", "2026-12-30", "2027-01-20"],
                                            sent: [], today: "2027-01-13")
        XCTAssertEqual(changes.log, ["2027-01-12"])  // not before the start, not the future
        XCTAssertEqual(changes.unlog, [])
    }

    func testTakesBackOnlyWhatThisPhoneSent() throws {
        let c = try challenge(checks: [("me", "2027-01-11"), ("me", "2027-01-12")])
        let changes = ChallengeSync.changes(c, me: "me", habitDays: [], sent: ["2027-01-12"], today: "2027-01-13")
        XCTAssertEqual(changes.unlog, ["2027-01-12"])
    }

    func testNothingWhenNotInIt() throws {
        let c = try challenge(state: "done")
        XCTAssertEqual(ChallengeSync.changes(c, me: "me", habitDays: ["2027-01-12"], sent: [], today: "2027-01-13"), .init())
        let invited = try challenge()
        XCTAssertEqual(ChallengeSync.changes(invited, me: "sam", habitDays: ["2027-01-12"], sent: [], today: "2027-01-13"), .init())
    }
}
