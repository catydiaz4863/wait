import XCTest
@testable import Wait

final class TipsTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now  // Wed Dec 9, 10:00

    private func context(_ items: [Item] = [], friends: Bool = true, mustIsBig: Bool = false,
                         wakes: Set<String> = []) -> TipContext {
        // Someone with a habit already, so the habit tip stays out of the general order.
        TipContext(items: items, friendsAvailable: friends, mustIsBig: mustIsBig, wakeItemIds: wakes, habitCount: 1)
    }

    /// Opened wait. for the first time yesterday.
    private func log() -> TipLog {
        var log = TipLog()
        log.firstSeen = TestClock.date(2026, 12, 8, 9)
        return log
    }

    private func plan(_ title: String, at date: Date, must: Bool = false) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = date
        if must { item.importance = .must }
        return item
    }

    func testNoTipsOnTheFirstDay() {
        var first = TipLog()
        first.firstSeen = TestClock.date(2026, 12, 9, 8)
        XCTAssertNil(Tips.pick(context(), log: first, now: now, calendar: calendar))
        XCTAssertNil(Tips.pick(context(), log: TipLog(), now: now, calendar: calendar))
    }

    func testACalendarTipComesBeforeGeneralOnes() {
        let dentist = plan("Dentist", at: TestClock.date(2026, 12, 9, 14), must: true)
        let tip = Tips.pick(context([dentist]), log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .bigCards)
        XCTAssertEqual(tip?.action, .notificationStyle)
    }

    func testNoBigCardTipWhenMustDosAreAlreadyBig() {
        let dentist = plan("Dentist", at: TestClock.date(2026, 12, 9, 14), must: true)
        let tip = Tips.pick(context([dentist], mustIsBig: true), log: log(), now: now, calendar: calendar)
        XCTAssertNotEqual(tip?.feature, .bigCards)
    }

    func testEarlyMustPlanTomorrowOffersAWakeUp() {
        let flight = plan("Flight", at: TestClock.date(2026, 12, 10, 6), must: true)
        let tip = Tips.pick(context([flight], mustIsBig: true), log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .wakeUps)
        XCTAssertEqual(tip?.action, .wakeUp(itemId: flight.id))
        // Already has one: no tip about it.
        let again = Tips.pick(context([flight], mustIsBig: true, wakes: [flight.id]),
                              log: log(), now: now, calendar: calendar)
        XCTAssertNotEqual(again?.feature, .wakeUps)
    }

    func testUsedAndAnsweredTipsNeverShow() {
        var seen = log()
        seen.used = [.snap]
        seen.answered = [.holdToTalk]
        let tip = Tips.pick(context(), log: seen, now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .friend)
    }

    func testFriendTipOnlyWhenFriendsWork() {
        var seen = log()
        seen.used = [.snap, .holdToTalk]
        XCTAssertEqual(Tips.pick(context(friends: false), log: seen, now: now, calendar: calendar)?.feature,
                       .notificationStyle)
    }

    func testOneTipADay() {
        var seen = log()
        seen.shownDay = "2026-12-09"
        seen.shownTip = .snap
        // Still today's tip till I answer it…
        XCTAssertEqual(Tips.pick(context(), log: seen, now: now, calendar: calendar)?.feature, .snap)
        // …then none till tomorrow.
        seen.answered = [.snap]
        XCTAssertNil(Tips.pick(context(), log: seen, now: now, calendar: calendar))
        let tomorrow = TestClock.date(2026, 12, 10, 10)
        XCTAssertEqual(Tips.pick(context(), log: seen, now: tomorrow, calendar: calendar)?.feature, .holdToTalk)
    }

    func testEverythingUsedMeansNoTip() {
        var seen = log()
        seen.used = Set(Feature.allCases)
        let dentist = plan("Dentist", at: TestClock.date(2026, 12, 9, 14), must: true)
        XCTAssertNil(Tips.pick(context([dentist]), log: seen, now: now, calendar: calendar))
    }

    func testCatchesUpWhatIAlreadyUse() {
        var vitamins = Item(title: "Vitamins")
        vitamins.keepReminding = 30
        let used = Tips.alreadyUsed(items: [vitamins], friends: 1, places: 0, wakes: 2, pickedStyle: true)
        XCTAssertEqual(used, [.keepReminding, .friend, .wakeUps, .notificationStyle])
        XCTAssertEqual(Tips.alreadyUsed(items: [], friends: 0, places: 0, wakes: 0, pickedStyle: false), [])
    }

    func testLogSavesAndMarksUsed() {
        let defaults = UserDefaults(suiteName: "TipsTests")!
        defaults.removePersistentDomain(forName: "TipsTests")
        TipLog.markUsed(.snap, defaults)
        TipLog.markUsed(.snap, defaults)
        XCTAssertEqual(TipLog.load(defaults).used, [.snap])
        defaults.removePersistentDomain(forName: "TipsTests")
    }

    func testAFriendSharingTheirTimeOffersSeeWith() {
        var ctx = context()
        ctx.sharingFriend = "Angel"
        let tip = Tips.pick(ctx, log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .seeWith)
        XCTAssertEqual(tip?.action, .seeWith)
        XCTAssertEqual(tip?.title, "See your week with Angel 👀")
        // Not without friends working, and not once I've used it.
        XCTAssertNotEqual(Tips.pick(context(friends: false), log: log(), now: now, calendar: calendar)?.feature, .seeWith)
        var seen = log()
        seen.used = [.seeWith]
        XCTAssertNotEqual(Tips.pick(ctx, log: seen, now: now, calendar: calendar)?.feature, .seeWith)
    }

    func testThreePeopleOnAPlanOffersAnOccasion() {
        var party = plan("Game night", at: TestClock.date(2026, 12, 12, 19))
        party.people = ["Angel", "Sam"]
        XCTAssertNotEqual(Tips.pick(context([party]), log: log(), now: now, calendar: calendar)?.feature, .occasion)
        party.people = ["Angel", "Sam", "Jo"]
        let tip = Tips.pick(context([party]), log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .occasion)
        XCTAssertEqual(tip?.action, .occasion)
    }

    func testAThirdFriendOffersCircles() {
        var ctx = context()
        ctx.friendCount = 2
        XCTAssertNotEqual(Tips.pick(ctx, log: log(), now: now, calendar: calendar)?.feature, .circles)
        ctx.friendCount = 3
        XCTAssertEqual(Tips.pick(ctx, log: log(), now: now, calendar: calendar)?.feature, .circles)
        ctx.circleCount = 1
        XCTAssertNotEqual(Tips.pick(ctx, log: log(), now: now, calendar: calendar)?.feature, .circles)
        XCTAssertTrue(Tips.alreadyUsed(items: [], friends: 3, places: 0, wakes: 0, pickedStyle: false, circles: 1)
            .contains(.circles))
    }

    func testOnlyTheNewerFeaturesAreMarkedNew() {
        XCTAssertEqual(Set(Feature.allCases.filter(\.isNew)), [.startHabit, .challenge, .monthEmoji])
    }

    func testNoHabitsOffersStartingOne() {
        var ctx = context()
        ctx.habitCount = 0
        let tip = Tips.pick(ctx, log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .startHabit)
        XCTAssertEqual(tip?.action, .habits)
        XCTAssertTrue(Tips.alreadyUsed(items: [], friends: 0, places: 0, wakes: 0, pickedStyle: false, habits: 2)
            .contains(.startHabit))
    }

    func testChallengeTipOnlyForPeopleWhoCanSeeChallenges() {
        var ctx = context()
        ctx.friendCount = 1
        XCTAssertNotEqual(Tips.pick(ctx, log: log(), now: now, calendar: calendar)?.feature, .challenge)
        ctx.challengesShown = true
        let tip = Tips.pick(ctx, log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .challenge)
        XCTAssertEqual(tip?.action, .newChallenge)
        // Not without a friend to challenge.
        ctx.friendCount = 0
        XCTAssertNotEqual(Tips.pick(ctx, log: log(), now: now, calendar: calendar)?.feature, .challenge)
        XCTAssertTrue(Tips.alreadyUsed(items: [], friends: 1, places: 0, wakes: 0, pickedStyle: false, challenges: 1)
            .contains(.challenge))
    }

    func testAPlanComingUpOffersTheMonthEmojis() {
        let dinner = plan("Dinner with Maya", at: TestClock.date(2026, 12, 18, 19))
        XCTAssertNotEqual(Tips.pick(context(), log: log(), now: now, calendar: calendar)?.feature, .monthEmoji)
        let tip = Tips.pick(context([dinner]), log: log(), now: now, calendar: calendar)
        XCTAssertEqual(tip?.feature, .monthEmoji)
        XCTAssertEqual(tip?.action, .month)
    }

    func testEveryFeatureHasATryIt() {
        for feature in Feature.allCases {
            XCTAssertNotEqual(feature.tryIt, .none, feature.rawValue)
        }
    }
}

final class ChatTipsTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func flight() -> Item {
        var item = Item(title: "Flight to Austin")
        item.kind = .plan
        item.importance = .must
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, 10, 6)
        return item
    }

    private func vitamins() -> Item {
        var item = Item(title: "Vitamins")
        item.repeatRule = RepeatRule(unit: .day)
        return item
    }

    func testEarlyPlanAndDailyThingGetButtons() {
        let tips = Tips.chatTips(created: [flight(), vitamins()], wakeUps: [], used: [], calendar: calendar)
        XCTAssertEqual(tips.map(\.feature), [.wakeUps, .keepReminding])
        XCTAssertEqual(tips.first?.text, "Wake me up for Flight to Austin")
        XCTAssertEqual(tips.first?.label, "⏰ Wake me up for Flight to Austin?")
    }

    func testNoWakeButtonWhenItAlreadyHasOne() {
        let plan = flight()
        let tips = Tips.chatTips(created: [plan], wakeUps: [plan.id], used: [], calendar: calendar)
        XCTAssertTrue(tips.isEmpty)
    }

    func testUsedFeaturesGetNoButton() {
        let tips = Tips.chatTips(created: [flight(), vitamins()], wakeUps: [], used: [.wakeUps, .keepReminding],
                                 calendar: calendar)
        XCTAssertTrue(tips.isEmpty)
    }

    func testAToDoWithNoTimeOffersFindingOne() {
        let tips = Tips.chatTips(created: [Item(title: "Laundry")], wakeUps: [], used: [], calendar: calendar)
        XCTAssertEqual(tips.map(\.text), ["When am I free for Laundry?"])
    }

    func testAtMostTwo() {
        let tips = Tips.chatTips(created: [flight(), vitamins(), Item(title: "Laundry")], wakeUps: [], used: [],
                                 calendar: calendar)
        XCTAssertEqual(tips.count, 2)
    }
}
