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
        draft.startWeeks = 0
        XCTAssertEqual(draft.startsOn(now: wednesday, timeZone: tz), "2027-01-04")
        draft.startWeeks = 1
        XCTAssertEqual(draft.startsOn(now: wednesday, timeZone: tz), "2027-01-11")
        draft.startWeeks = 3
        XCTAssertEqual(draft.startsOn(now: wednesday, timeZone: tz), "2027-01-25")
        draft.weeks = 6
        draft.startWeeks = 1
        XCTAssertEqual(draft.endsOn(now: wednesday, timeZone: tz), "2027-02-21")  // a Sunday
        // Wednesday: this week is still a choice. Thursday: only the next Mondays.
        XCTAssertEqual(ChallengeDraft.startChoices(now: wednesday, timeZone: tz), [0, 1, 2])
        let thursday = wednesday.addingTimeInterval(86_400)
        XCTAssertEqual(ChallengeDraft.startChoices(now: thursday, timeZone: tz), [1, 2])
        // Picking a day on the calendar starts it on the Monday on or after it.
        XCTAssertEqual(ChallengeDraft.weeksAhead(toStart: "2027-02-01", now: wednesday, timeZone: tz), 4)  // a Monday
        XCTAssertEqual(ChallengeDraft.weeksAhead(toStart: "2027-02-03", now: wednesday, timeZone: tz), 5)  // Wed → Mon, Feb 8
        XCTAssertEqual(ChallengeDraft.weeksAhead(toStart: "2027-01-06", now: thursday, timeZone: tz), 1)   // past: next Monday
        XCTAssertEqual(ChallengeDraft.weeksAhead(toStart: "2028-01-01", now: wednesday, timeZone: tz), 26) // at most 6 months
        // Stakes start empty: the fields show a faded example.
        XCTAssertEqual(ChallengeDraft().weeklyStake, "")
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

    // MARK: - Badges and totals

    /// A finished 2-week challenge between me and Angel.
    private func finished(_ id: String, title: String = "Gym", emoji: String = "🏋️", host: String = "me", mode: String = "goal",
                          iWon: Bool = true, settled: Bool = true) throws -> Challenge {
        let winner = iWon ? "me" : "angel", loser = iWon ? "angel" : "me"
        let settledBy = settled ? "\"\(loser)\"" : ""
        let json = """
        {"id":"\(id)","host":"\(host)","title":"\(title)","emoji":"\(emoji)","mode":"\(mode)","weeks":2,"startsOn":"2026-0\(id.count)-05",
         "tz":"UTC","weeklyStake":"Coffee","finalStake":"Dinner","teamWeeks":0,"photos":false,"state":"done",
         "endedAt":"2026-03-01T09:00:00.000Z","week":null,"today":"2026-03-02",
         "people":[{"id":"me","name":"Cat","status":"in","goal":1,"habit":"h1","pausedWeek":null},
                   {"id":"angel","name":"Angel","status":"in","goal":1,"habit":null,"pausedWeek":null}],
         "checks":[{"who":"me","day":"2026-0\(id.count)-05","tags":[],"photoId":null,"reactions":[]}],
         "results":[{"week":0,"final":false,"winners":["\(winner)"],"losers":["\(loser)"],"team":false,"settled":[\(settledBy)]},
                    {"week":2,"final":true,"winners":["\(winner)"],"losers":["\(loser)"],"team":false,"settled":[]}],
         "keptPhotos":[],"canSeePhotos":"none","nudgesLeft":0}
        """
        return try JSONDecoder().decode(Challenge.self, from: Data(json.utf8))
    }

    func testGymRatAfterThreeGymChallenges() throws {
        let two = try [finished("a"), finished("bb")]
        XCTAssertFalse(ChallengeBadges.earned(two, me: "me").contains(.gymRat))
        let three = try two + [finished("ccc", title: "Morning run", emoji: "🏃")]
        XCTAssertTrue(ChallengeBadges.earned(three, me: "me").contains(.gymRat))
        XCTAssertFalse(ChallengeBadges.earned(three, me: "me").contains(.bookworm))
    }

    func testOnARollOnlyWhileItsTrue() throws {
        let rolling = try [finished("a"), finished("bb"), finished("ccc")]
        XCTAssertTrue(ChallengeBadges.earned(rolling, me: "me").contains(.onARoll))
        let broken = try rolling + [finished("dddd", iWon: false)]
        XCTAssertFalse(ChallengeBadges.earned(broken, me: "me").contains(.onARoll))
    }

    func testGoodSportSettlesEveryStake() throws {
        XCTAssertTrue(ChallengeBadges.earned([try finished("a", iWon: false, settled: true)], me: "me").contains(.goodSport))
        XCTAssertFalse(ChallengeBadges.earned([try finished("a", iWon: false, settled: false)], me: "me").contains(.goodSport))
        // Never owed anything: not earned yet.
        XCTAssertFalse(ChallengeBadges.earned([try finished("a")], me: "me").contains(.goodSport))
    }

    func testNeverMissedAndTotals() throws {
        // Goal 1 a week, but only week 1 was logged.
        let c = try finished("a")
        XCTAssertFalse(ChallengeBadges.earned([c], me: "me").contains(.neverMissed))
        let totals = ChallengeBadges.totals([c, try finished("bb", iWon: false)], me: "me")
        XCTAssertEqual(totals, .init(finished: 2, checkIns: 2, weeksWon: 1, won: 1))
    }

    // MARK: - The usual-day reminder

    func testRemindsOnUsualDaysOnlyIfNotLogged() throws {
        // Wed Jan 13 2027, 10 AM in Chicago. Gym usually Mon, Wed, Fri 6–7 PM.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 13, hour: 10))!
        var habit = Habit(name: "Gym", emoji: "🏋️", perWeek: 3)
        habit.id = "h1"
        habit.usualStart = 18 * 60
        habit.usualEnd = 19 * 60
        habit.usualDays = [2, 4, 6]
        let c = try challenge(checks: [("angel", "2027-01-13")])
        let planned = ChallengeReminders.planned([c], habits: [habit], checkedDays: { _ in ["2027-01-15"] }, me: "me",
                                                 now: now, calendar: calendar)
        // Wed 13 (today) and Mon 18; Fri 15 is logged already.
        XCTAssertEqual(planned.map(\.id), ["challenge-reminder.c1.2027-01-13", "challenge-reminder.c1.2027-01-18"])
        XCTAssertEqual(planned[0].title, "🏋️ Gym day?")
        XCTAssertEqual(planned[0].body, "Angel already went 👀")
        XCTAssertEqual(planned[1].body, "It counts for your challenge with Angel.")
        XCTAssertEqual(calendar.component(.hour, from: planned[0].fireDate), 19)
    }

    func testNoReminderWithoutUsualDays() throws {
        var habit = Habit(name: "Gym", emoji: "🏋️", perWeek: 3)
        habit.id = "h1"
        let planned = ChallengeReminders.planned([try challenge()], habits: [habit], checkedDays: { _ in [] }, me: "me",
                                                 now: Date(), calendar: .current)
        XCTAssertEqual(planned, [])
    }

    // MARK: - On Home

    func testHomeLineShowsEveryoneThisWeek() throws {
        let c = try challenge(checks: [("me", "2027-01-11"), ("angel", "2027-01-12"), ("angel", "2027-01-13")])
        XCTAssertEqual(ChallengeText.withWhom(c, me: "me"), "Gym with Angel")
        XCTAssertEqual(ChallengeText.homeLine(c, me: "me"), "Week 2 of 6 · You 1/3 · Angel 2/2")
    }

    // MARK: - A second habit with the same name

    func testSameNamedHabitsAreFound() {
        var gym = Habit(name: "Gym", emoji: "🏋️", perWeek: 3)
        gym.createdAt = Date(timeIntervalSince1970: 1)
        var again = Habit(name: " gym ", emoji: "🏋️", perWeek: 3)
        again.createdAt = Date(timeIntervalSince1970: 2)
        let read = Habit(name: "Read", emoji: "📖", perWeek: 3)
        XCTAssertEqual(ChallengeSync.sameName("GYM", in: [read, gym, again])?.id, gym.id)
        XCTAssertNil(ChallengeSync.sameName("Run", in: [read, gym]))
        XCTAssertEqual(ChallengeSync.twins(of: again, in: [read, gym, again]).map(\.id), [gym.id])
        XCTAssertEqual(ChallengeSync.twins(of: read, in: [read, gym, again]), [])
    }

    // MARK: - The top card and tags (mockup 3)

    func testWeekBlocksSayWhoTookIt() throws {
        func result(_ winners: [String], _ losers: [String]) throws -> Challenge.Result {
            func list(_ ids: [String]) -> String { "[" + ids.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
            let json = "{\"week\":0,\"final\":false,\"winners\":\(list(winners)),\"losers\":\(list(losers)),\"team\":false,\"settled\":[]}"
            return try JSONDecoder().decode(Challenge.Result.self, from: Data(json.utf8))
        }
        let c = try challenge()
        XCTAssertEqual(ChallengeVersusCard.label(try result(["me", "angel"], []), in: c, me: "me"), "BOTH")
        XCTAssertEqual(ChallengeVersusCard.label(try result(["me"], ["angel"]), in: c, me: "me"), "YOU")
        XCTAssertEqual(ChallengeVersusCard.label(try result(["angel"], ["me"]), in: c, me: "me"), "ANGEL")
        XCTAssertEqual(ChallengeVersusCard.label(try result([], ["me", "angel"]), in: c, me: "me"), "·")
    }

    func testTagIdeasFitTheChallenge() throws {
        let c = try challenge()
        XCTAssertEqual(ChallengeTagRow.suggestions(for: c, me: "me"), ["Leg day", "Arms", "Cardio", "With Angel", "PR!", "Felt great"])
        XCTAssertEqual(ChallengeTagRow.suggestions(for: c, me: "me", tags: ["Back day"]).first, "Back day")
    }
}
