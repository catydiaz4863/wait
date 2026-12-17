import XCTest
@testable import Wait

/// Settings → How you plan: what each answer says it changes, and the Ideas settings.
final class PlanSummaryTests: XCTestCase {
    func testEachPlanningStyleSaysWhatItChanges() {
        for planning in SetupAnswers.Planning.allCases {
            XCTAssertEqual(PlanSummary.changes(planning).count, 4)
        }
        XCTAssertTrue(PlanSummary.changes(.messy).contains { $0.contains("Month") })
        XCTAssertTrue(PlanSummary.changes(.byTheHour).contains { $0.contains("3 days") })
        XCTAssertTrue(PlanSummary.changes(.inBetween).contains { $0.contains("Week") })
    }

    func testDayLineMatchesTheRules() {
        XCTAssertEqual(PlanSummary.dayLine(.early),
                       "Rundown 6:30 AM · check-in 7:30 PM · quiet 9 PM – 6 AM · suggests times 6 AM – 9 PM")
        XCTAssertEqual(PlanSummary.dayLine(.nightOwl),
                       "Rundown 10 AM · check-in 10 PM · quiet 12:30 AM – 9:30 AM · suggests times 10 AM – 11:30 PM")
        XCTAssertTrue(PlanSummary.dayLine(.regular).hasSuffix("suggests times around your usual hours"))
    }

    func testSummaryLines() {
        var answers = SetupAnswers()
        answers.planning = .messy
        answers.day = .early
        answers.plate = [.life, .school]
        let lines = PlanSummary.lines(answers, ideas: .freeDays, schedules: 1)
        XCTAssertEqual(lines, ["🌅 Day starts 6:30 AM · 🤫 quiet from 9 PM",
                               "🔕 Few reminders · 📅 Calendar opens on Month",
                               "🏷 Work & school apart · 1 schedule · ✨ Ideas on free days"])
        answers.plate = [.life]
        XCTAssertEqual(PlanSummary.lines(answers, ideas: .off, schedules: 0).last, "✨ Ideas off")
    }

    func testMoodsCanBeTurnedOff() {
        let off = Ideas.offMoods("chores,nope")
        XCTAssertEqual(off, [.chores])
        XCTAssertEqual(Ideas.raw([.meTime, .social]), "social,meTime")
        XCTAssertEqual(Ideas.order([:], getAhead: true, off: off), [.social, .meTime, .getAhead])
    }

    func testUsualMoodNeedsAFewPicks() {
        XCTAssertNil(Ideas.usual(["social": 2]))
        XCTAssertEqual(Ideas.usual(["social": 3, "chores": 1]), .social)
    }


    func testShowModeComesFromTheOldSwitch() {
        let defaults = UserDefaults(suiteName: "PlanSummaryTests.show")!
        defaults.removePersistentDomain(forName: "PlanSummaryTests.show")
        XCTAssertEqual(Ideas.showMode(defaults), .freeDays, "New people: free days")
        defaults.set(false, forKey: Ideas.enabledKey)
        XCTAssertEqual(Ideas.showMode(defaults), .off, "Turned off before: still off")
        defaults.set(Ideas.ShowMode.everyDay.rawValue, forKey: Ideas.showKey)
        XCTAssertEqual(Ideas.showMode(defaults), .everyDay)
    }

    func testWhereTheSparkleShows() {
        XCTAssertTrue(Ideas.showsButton(.everyDay, freeDay: false))
        XCTAssertTrue(Ideas.showsButton(.freeDays, freeDay: true))
        XCTAssertFalse(Ideas.showsButton(.freeDays, freeDay: false))
        XCTAssertFalse(Ideas.showsButton(.off, freeDay: true))
        XCTAssertTrue(Ideas.showsCard(.everyDay, freeDay: true, hiddenToday: false))
        XCTAssertFalse(Ideas.showsCard(.everyDay, freeDay: false, hiddenToday: false), "Busy day: no card")
        XCTAssertFalse(Ideas.showsCard(.freeDays, freeDay: true, hiddenToday: true), "✕ until tomorrow")
        XCTAssertFalse(Ideas.showsCard(.off, freeDay: true, hiddenToday: false))
    }
}
