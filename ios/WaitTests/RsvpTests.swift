import XCTest
@testable import Wait

/// Answering friends' events and occasions (36).
@MainActor
final class RsvpTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func event(_ title: String, day: Int, hour: Int) -> Item {
        var item = Item(id: "e-\(title)", title: title)
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, hour)
        item.endAt = TestClock.date(2026, 12, day, hour + 2)
        return item
    }

    private func invite(_ item: Item, status: String = "invited") -> Share {
        Share(id: item.id, kind: .event, createdBy: "leo", myStatus: status,
              members: [Share.Member(id: "leo", name: "Leo", status: "going", me: false),
                        Share.Member(id: "cat", name: "Cat", status: status, me: true)],
              nudgesForMe: [], myNudges: [], event: SharedEvent(item), listName: nil)
    }

    // MARK: Answer needed

    func testOnlyUnansweredInvitesStillToComeNeedAnAnswer() {
        let party = event("Party", day: 12, hour: 19)
        let brunch = event("Brunch", day: 11, hour: 11)
        let gone = event("Yesterday", day: 8, hour: 19)
        let answers = AnswerNeeded.all(
            shares: [invite(party), invite(brunch), invite(gone), invite(event("Going", day: 13, hour: 9), status: "going")],
            plans: [], now: TestClock.now, calendar: calendar)
        XCTAssertEqual(answers.map(\.title), ["Brunch", "Party"])
        XCTAssertEqual(answers.first?.hostName, "Leo")
        XCTAssertEqual(answers.first?.source, .share(brunch.id))
        XCTAssertTrue(answers.allSatisfy { AnswerNeeded.isStandIn($0.item) })
        // Not mine yet: a stand-in id, never the real one.
        XCTAssertNotEqual(answers.first?.item.id, brunch.id)
        XCTAssertEqual(answers.first?.detail(now: TestClock.now, calendar: calendar), "Fri 11 AM · Leo invited you")
    }

    func testAnInviteTomorrowSaysTomorrow() {
        let answers = AnswerNeeded.all(shares: [invite(event("Dinner", day: 10, hour: 19))], plans: [],
                                       now: TestClock.now, calendar: calendar)
        XCTAssertEqual(answers.first?.detail(now: TestClock.now, calendar: calendar), "Tomorrow 7 PM · Leo invited you")
    }

    // MARK: Crossed out

    func testCrossedOutStaysOnTheCalendarAndDroppedDoesNot() {
        var item = event("Movie", day: 12, hour: 19)
        XCTAssertTrue(item.showsOnCalendar)
        item.status = .dropped
        XCTAssertFalse(item.showsOnCalendar)
        item.crossedOut = true
        XCTAssertTrue(item.showsOnCalendar)
        item.deletedAt = TestClock.now
        XCTAssertFalse(item.showsOnCalendar)
    }

    // MARK: Notifications (36.4)

    func testMaybeRemindersGetCloserToTheDay() {
        let now = TestClock.now  // Wed Dec 9
        XCTAssertEqual(RsvpNotes.maybeDaysBefore(start: TestClock.date(2026, 12, 12, 19), now: now, calendar: calendar), [1])
        XCTAssertEqual(RsvpNotes.maybeDaysBefore(start: TestClock.date(2026, 12, 30, 19), now: now, calendar: calendar), [7, 1])
        XCTAssertEqual(RsvpNotes.maybeDaysBefore(start: TestClock.date(2027, 2, 9, 19), now: now, calendar: calendar), [14, 1])
    }

    func testAMaybeThisWeekIsAskedTheEveningBefore() {
        var party = event("Party", day: 12, hour: 19)
        party.firmness = .tentative
        let notes = RsvpNotes.maybe(party, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(notes.map(\.fireDate), [TestClock.date(2026, 12, 11, 18)])
        XCTAssertEqual(notes.first?.title, "🤔 Still a maybe? Party is tomorrow")
        XCTAssertEqual(notes.first?.category, .rsvp)
    }

    func testAMaybeLaterThisMonthIsAskedAWeekBeforeAndTheDayBefore() {
        var party = event("Party", day: 23, hour: 19)
        party.firmness = .tentative
        let notes = RsvpNotes.maybe(party, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(notes.map(\.fireDate), [TestClock.date(2026, 12, 16, 18), TestClock.date(2026, 12, 22, 18)])
        XCTAssertEqual(notes.first?.title, "🤔 Still a maybe? Party is in a week")
    }

    func testAMaybeOnAFriendsEventUsesTheseInsteadOfTheUsualAsk() {
        var party = event("Party", day: 12, hour: 19)
        party.firmness = .tentative
        let invited = NotificationPlanner.plan(items: [party], now: TestClock.now, calendar: calendar, invited: [party.id])
            .filter { $0.itemID == party.id }
        XCTAssertEqual(invited.map(\.category), [.rsvp])
        let mine = NotificationPlanner.plan(items: [party], now: TestClock.now, calendar: calendar)
            .filter { $0.itemID == party.id }
        XCTAssertEqual(mine.map(\.category), [.maybe])
    }

    func testStillNoAnswerGetsOneNudgeTwoDaysBefore() {
        let answers = AnswerNeeded.all(shares: [invite(event("Party", day: 13, hour: 19))], plans: [],
                                       now: TestClock.now, calendar: calendar)
        let notes = RsvpNotes.nudges(answers, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(notes.map(\.fireDate), [TestClock.date(2026, 12, 11, 18)])
        XCTAssertEqual(notes.first?.title, "⏳ Party is in 2 days")
        XCTAssertEqual(notes.first?.body, "Leo is waiting on your answer. Going?")
        XCTAssertEqual(notes.first?.itemID, answers.first?.id)
        // Too late for that: no nudge.
        XCTAssertEqual(RsvpNotes.nudges(answers, now: TestClock.date(2026, 12, 12, 9), calendar: calendar), [])
    }

    func testANotificationKnowsWhichInviteItsAbout() {
        XCTAssertEqual(RsvpNotes.source(forItem: "answer-share-s1"), .share("s1"))
        XCTAssertEqual(RsvpNotes.source(forItem: "answer-plan-p1"), .plan("p1"))
    }

    // MARK: Setting (36.6)

    func testCantGoKeepsItByDefaultAndAskCountsAsKeep() {
        let saved = UserDefaults.standard.string(forKey: CantGo.key)
        defer { UserDefaults.standard.set(saved, forKey: CantGo.key) }
        UserDefaults.standard.removeObject(forKey: CantGo.key)
        XCTAssertEqual(CantGo.current, .keep)
        CantGo.current = .ask
        XCTAssertTrue(CantGo.keepsWithoutAsking)
        CantGo.current = .remove
        XCTAssertFalse(CantGo.keepsWithoutAsking)
    }
}
