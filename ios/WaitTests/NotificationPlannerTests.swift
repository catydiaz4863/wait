import XCTest
@testable import Wait

final class NotificationPlannerTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func plan(_ items: [Item], now: Date = TestClock.now) -> [PlannedNotification] {
        NotificationPlanner.plan(items: items, now: now, calendar: calendar)
    }

    /// A plan at an exact time (heads-up before, check-in after).
    private func exact(_ title: String, day: Int, hour: Int, minute: Int = 0, kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, hour, minute)
        return item
    }

    func testNothingPlannedForAnEmptyLife() {
        XCTAssertTrue(plan([]).isEmpty)
    }

    func testBriefOnlyOnDaysWithSomething() {
        // Now is Wed Dec 9, 10:00, so today's 8:00 brief has already passed.
        let items: [Item] = [.on(10, "Call landlord"), .on(12, "Hang out")]
        let briefs = plan(items).filter { $0.kind == .brief }

        // Both are nice-to-haves, so a missed one doesn't carry into later briefs.
        XCTAssertEqual(briefs.map(\.fireDate), [
            TestClock.date(2026, 12, 10, 8),
            TestClock.date(2026, 12, 12, 8),
        ])
        XCTAssertEqual(briefs.first?.title, "☀️ Today")
        XCTAssertTrue(briefs.first?.body.contains("Call landlord") ?? false)

        // Even a must doesn't carry into later briefs: today stays today.
        var rent = Item.on(10, "Pay rent")
        rent.importance = .must
        let rentBriefs = plan([rent]).filter { $0.kind == .brief }
        XCTAssertEqual(rentBriefs.map(\.fireDate), [TestClock.date(2026, 12, 10, 8)])
    }

    func testReminderAndCheckInForExactTimes() {
        let brunch = exact("Brunch with Maya", day: 10, hour: 11)
        let notes = plan([brunch]).filter { $0.itemID == brunch.id }

        XCTAssertEqual(notes.map(\.kind), [.reminder, .checkIn])
        XCTAssertEqual(notes.map(\.fireDate), [
            TestClock.date(2026, 12, 10, 10, 30),  // in between: 30 min before
            TestClock.date(2026, 12, 10, 12),
        ])
        XCTAssertEqual(notes.last?.body, "Did it happen?")
    }

    func testTimedToDoPingsRightAtItsTime() {
        let dishes = exact("Wash the dishes", day: 9, hour: 11, kind: .task)
        let notes = plan([dishes]).filter { $0.itemID == dishes.id }

        XCTAssertEqual(notes.map(\.kind), [.due])
        XCTAssertEqual(notes.first?.fireDate, TestClock.date(2026, 12, 9, 11))
        XCTAssertEqual(notes.first?.category, .due)
    }

    func testImportantTimedToDoGetsAHeadsUpToo() {
        var dentist = exact("Dentist", day: 10, hour: 14, kind: .task)
        dentist.importance = .must
        let notes = plan([dentist]).filter { $0.itemID == dentist.id }

        XCTAssertEqual(notes.map(\.kind), [.reminder, .due])
        XCTAssertEqual(notes.first?.fireDate, TestClock.date(2026, 12, 10, 13, 30))
        XCTAssertTrue(notes.first?.body.hasPrefix("In 30 min · ") ?? false)
    }

    func testHeadsUpSaysTheRealLead() {
        XCTAssertEqual(NotificationPlanner.leadText(30 * 60), "In 30 min")
        XCTAssertEqual(NotificationPlanner.leadText(60 * 60), "In 1 hour")
        XCTAssertEqual(NotificationPlanner.leadText(2 * 60 * 60), "In 2 hours")
    }

    func testTimedToDoRingsEvenInQuietHours() {
        let pills = exact("Take pills", day: 9, hour: 23, kind: .task)
        let notes = plan([pills]).filter { $0.itemID == pills.id }
        XCTAssertEqual(notes.map(\.fireDate), [TestClock.date(2026, 12, 9, 23)])
    }

    func testCheckInFollowsTheEndTimeWhenThereIsOne() {
        var doctor = exact("Doctor", day: 10, hour: 14)
        doctor.endAt = TestClock.date(2026, 12, 10, 14, 30)
        let checkIn = plan([doctor]).first { $0.kind == .checkIn }

        XCTAssertEqual(checkIn?.fireDate, TestClock.date(2026, 12, 10, 14, 45))
    }

    func testQuietHoursSkipLateNotifications() {
        // Reminder at 22:00 and check-in at 00:00 both fall in quiet hours (22:00–7:30).
        let lateShow = exact("Late show", day: 10, hour: 23)
        let notes = plan([lateShow]).filter { $0.itemID == lateShow.id }

        XCTAssertTrue(notes.isEmpty)
        XCTAssertTrue(NotificationRules.standard.isQuiet(TestClock.date(2026, 12, 10, 7, 0), calendar: calendar))
        XCTAssertFalse(NotificationRules.standard.isQuiet(TestClock.date(2026, 12, 10, 7, 30), calendar: calendar))
    }

    func testDoneAndPastThingsAreNotPlanned() {
        var done = exact("Already done", day: 10, hour: 11)
        done.status = .done
        done.completedAt = TestClock.now
        let past = exact("This morning", day: 9, hour: 7)

        let itemNotes = plan([done, past]).filter { $0.itemID != nil }
        XCTAssertTrue(itemNotes.isEmpty)
    }

    func testSweepCountsDoneAndListsLeftovers() {
        var finished = Item(title: "Gym")
        finished.status = .done
        finished.completedAt = TestClock.date(2026, 12, 9, 9)
        let leftover = Item.on(9, "Pay rent")

        let sweep = plan([finished, leftover]).first { $0.kind == .sweep }

        XCTAssertEqual(sweep?.fireDate, TestClock.date(2026, 12, 9, 20))
        XCTAssertEqual(sweep?.title, "🌙 How'd today go?")
        XCTAssertEqual(sweep?.body, "1 done ✨\nStill open: Pay rent\nTap to talk it through.")
    }

    func testSweepGivesHeadsUpForCantMissPlansTomorrow() {
        var concert = Item.on(10, "Concert")
        concert.kind = .plan
        concert.firmness = .locked

        let tomorrow = plan([concert]).first { $0.kind == .tomorrow }

        XCTAssertEqual(tomorrow?.fireDate, TestClock.date(2026, 12, 9, 18, 30))
        XCTAssertEqual(tomorrow?.title, "📅 Tomorrow")
        XCTAssertTrue(tomorrow?.body.contains("🔒 Concert") ?? false)
        // A quiet day with nothing done: no "How'd today go?".
        XCTAssertNil(plan([concert]).first { $0.kind == .sweep && $0.fireDate == TestClock.date(2026, 12, 9, 20) })
    }

    func testSweepIsTalkOrNotNow() {
        let leftover = Item.on(9, "Closet")
        var finished = Item(title: "Gym")
        finished.status = .done
        finished.completedAt = TestClock.date(2026, 12, 9, 9)

        let withLeftovers = plan([leftover]).first { $0.kind == .sweep }
        let allClear = plan([finished]).first { $0.kind == .sweep }

        XCTAssertEqual(withLeftovers?.category, .sweep)
        XCTAssertEqual(allClear?.category, .sweep)
        XCTAssertEqual(allClear?.body, "1 done ✨ All clear.\nTap to talk it through.")
    }

    func testResurfacingNotifications() {
        var clothes = Item(title: "Buy clothes")
        clothes.nextCheckAt = TestClock.date(2026, 12, 10, 12, 30)
        var lastCall = Item(title: "Clean closet")
        lastCall.nextCheckAt = TestClock.date(2026, 12, 11, 12, 30)
        lastCall.resurfaceCount = ResurfaceRules.standard.lastNiceAsk
        var waiting = Item(title: "Photoshoot date")
        waiting.kind = .loop
        waiting.status = .waiting
        waiting.waitingOn = "Priya"
        waiting.nextCheckAt = TestClock.date(2026, 12, 12, 12, 30)
        var money = Item(title: "Pay Priya back $40")
        money.kind = .money
        money.nextCheckAt = TestClock.date(2026, 12, 13, 12, 30)

        let notes = plan([clothes, lastCall, waiting, money]).filter { $0.kind == .resurface }

        XCTAssertEqual(notes.map(\.category), [.resurface, .lastCall, .waiting, .money])
        XCTAssertEqual(notes.map(\.body), [
            "Still on your list.",
            "Still want to do this?",
            "Still waiting on Priya?",
            "Still open. Settled yet?",
        ])
    }

    func testNothingBeyondTheSevenDayWindow() {
        let far = exact("Far away", day: 20, hour: 12)
        XCTAssertTrue(plan([far]).isEmpty)
    }

    func testIdsAreStableAcrossRuns() {
        let items: [Item] = [.on(10, "Call landlord"), exact("Brunch", day: 10, hour: 11)]
        XCTAssertEqual(plan(items).map(\.id), plan(items).map(\.id))
        XCTAssertTrue(plan(items).allSatisfy { $0.id.hasPrefix(NotificationPlanner.idPrefix) })
    }

    func testRespectsTheMaximum() {
        let many = (0..<50).map { exact("Thing \($0)", day: 10 + $0 % 5, hour: 12) }
        XCTAssertLessThanOrEqual(plan(many).count, NotificationRules.standard.maxPending)
    }

    // MARK: - One job each

    func testMorningShowsTheFirstThreeThenMore() {
        let items: [Item] = ["A", "B", "C", "D", "E"].map { .on(10, $0) }
        let brief = plan(items).first { $0.kind == .brief }
        XCTAssertEqual(brief?.title, "☀️ Today")
        XCTAssertEqual(brief?.body.split(separator: "\n").count, 4)
        XCTAssertTrue(brief?.body.hasSuffix("+ 2 more") ?? false)
    }

    func testEmojiSaysWhatKindItIs() {
        var concert = exact("Concert", day: 10, hour: 20)
        concert.firmness = .locked
        let dinner = exact("Dinner", day: 10, hour: 19)
        let laundry = exact("Laundry", day: 10, hour: 15, kind: .task)
        let already = exact("🎂 Party", day: 10, hour: 18)
        XCTAssertEqual(NotificationPlanner.tagged(concert), "🚨 Concert")
        XCTAssertEqual(NotificationPlanner.tagged(dinner), "📅 Dinner")
        XCTAssertEqual(NotificationPlanner.tagged(laundry), "⏰ Laundry")
        XCTAssertEqual(NotificationPlanner.tagged(already), "🎂 Party")
        XCTAssertEqual(plan([dinner]).first { $0.kind == .reminder }?.title, "📅 Dinner")
    }

    func testMaybePlanGetsOneQuietAskInsteadOfReminders() {
        // Sat Dec 12, 7 PM; now is Wed Dec 9, 10:00.
        var jazz = exact("Jazz in the park", day: 12, hour: 19)
        jazz.firmness = .tentative
        let notes = plan([jazz]).filter { $0.itemID == jazz.id }
        XCTAssertEqual(notes.map(\.kind), [.maybe])
        XCTAssertEqual(notes.first?.fireDate, TestClock.date(2026, 12, 10, 18))
        XCTAssertEqual(notes.first?.title, "🌱 Maybe this weekend")
        XCTAssertEqual(notes.first?.category, .maybe)
        XCTAssertEqual(notes.first?.silent, true)
        // "I'm going": a real plan, so the normal reminders come back.
        jazz.firmness = .flexible
        XCTAssertTrue(plan([jazz]).contains { $0.itemID == jazz.id && $0.kind == .reminder })
    }
}
