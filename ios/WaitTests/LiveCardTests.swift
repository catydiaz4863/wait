import XCTest
@testable import Wait

/// Which big lock-screen cards show, and when.
final class LiveCardTests: XCTestCase {
    private let calendar = TestClock.calendar
    private var now: Date { TestClock.now }  // Wed Dec 9, 10:00

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 9) -> Date { TestClock.date(2026, 12, day, hour, minute) }

    private func timed(_ title: String, hour: Int, minute: Int = 0, day: Int = 9, kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = at(hour, minute, day: day)
        return item
    }

    private func style(_ style: NotificationStyle) -> NotificationSettings {
        var settings = NotificationSettings()
        settings.pick(style)
        return settings
    }

    private func cards(_ items: [Item], _ settings: NotificationSettings, at date: Date? = nil,
                       answered: [String: Date] = [:], snoozed: [String: Date] = [:]) -> [LiveCardPlan.Card] {
        LiveCardPlan.cards(items: items, settings: settings, rules: NotificationRules(), now: date ?? now,
                           answered: answered, snoozed: snoozed, calendar: calendar)
    }

    func testSnoozeHidesTheCardThenItComesBack() {
        var dentist = timed("Dentist", hour: 14)
        dentist.location = "Smile Dental"
        let first = cards([dentist], style(.loud), at: at(13))
        XCTAssertEqual(first.count, 1)
        // Snoozed at 1:00 till 1:10: gone in between.
        let snoozed = [dentist.id: at(13, 10)]
        XCTAssertTrue(cards([dentist], style(.loud), at: at(13, 5), snoozed: snoozed).isEmpty)
        // Back at 1:10, same card, but a new key so "already shown" doesn't block it.
        let back = cards([dentist], style(.loud), at: at(13, 10), snoozed: snoozed)
        XCTAssertEqual(back.first?.state, first.first?.state)
        XCTAssertNotEqual(back.first?.key, first.first?.key)
        // The server is told to bring it back at 1:10 too, in case the app is closed.
        let later = LiveCardPlan.upcoming(items: [dentist], settings: style(.loud), rules: NotificationRules(),
                                          now: at(13, 1), snoozed: snoozed, calendar: calendar)
        XCTAssertEqual(later.first?.fireAt, at(13, 10))
        XCTAssertEqual(later.first?.card.key, back.first?.key)
    }

    func testLastCallIsTenMinutesBefore() {
        let dentist = timed("Dentist", hour: 14)
        // Stale = Snooze goes away and the card stays with On my way / Can't go / Tomorrow.
        XCTAssertEqual(cards([dentist], style(.loud), at: at(13)).first?.staleAt, at(13, 50))
    }

    func testLoudGivesPlansACard() {
        var dentist = timed("Dentist", hour: 14)
        dentist.location = "Smile Dental"
        XCTAssertTrue(cards([dentist], style(.loud)).isEmpty, "10 AM: too early")
        XCTAssertTrue(cards([dentist], style(.loud), at: at(12, 55)).isEmpty, "not yet")
        let shown = cards([dentist], style(.loud), at: at(13))  // an hour before
        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown[0].attributes.kind, .plan)
        XCTAssertEqual(shown[0].state.title, "Dentist")
        XCTAssertEqual(shown[0].state.subtitle, "Smile Dental")
        XCTAssertEqual(shown[0].state.start, at(14))
        XCTAssertEqual(shown[0].endAt, at(14, 30))
    }

    func testDemureNeverDoes() {
        XCTAssertTrue(cards([timed("Dentist", hour: 14)], style(.demure), at: at(13, 45)).isEmpty)
    }

    func testDynamicOnlyForMustDos() {
        var rent = timed("Pay rent", hour: 12, kind: .task)
        rent.importance = .must
        let lunch = timed("Lunch", hour: 12)
        let shown = cards([rent, lunch], style(.dynamic), at: at(11, 45))
        XCTAssertEqual(shown.map(\.state.title), ["Pay rent"])
        XCTAssertEqual(shown[0].attributes.kind, .todo)
    }

    func testFromAnHourBeforeUntilHalfAnHourAfter() {
        let later = timed("Dinner", hour: 19)
        let soon = timed("Call", hour: 10, minute: 20)
        let early = timed("Dentist", hour: 10, minute: 50)
        let started = timed("Standup", hour: 9, minute: 45)  // 15 min ago: still showing "Now"
        let over = timed("Gym", hour: 9)                     // an hour ago
        XCTAssertEqual(Set(cards([later, soon, early, started, over], style(.loud)).map(\.state.title)),
                       ["Standup", "Call"], "two at most, soonest first")
        XCTAssertEqual(cards([later, early], style(.loud)).map(\.state.title), ["Dentist"])
    }

    func testAtMostTwoSoonestFirst() {
        let items = [timed("C", hour: 15, minute: 20), timed("A", hour: 15), timed("B", hour: 15, minute: 10)]
        XCTAssertEqual(cards(items, style(.loud), at: at(14, 55)).map(\.state.title), ["A", "B"])
    }

    func testAnsweredOrDoneGoesAway() {
        let dentist = timed("Dentist", hour: 14)
        let t = at(13, 45)
        XCTAssertTrue(cards([dentist], style(.loud), at: t, answered: [dentist.id: at(14)]).isEmpty, "On my way")
        var done = dentist
        done.status = .done
        XCTAssertTrue(cards([done], style(.loud), at: t).isEmpty)
        XCTAssertFalse(cards([dentist], style(.loud), at: t, answered: [dentist.id: at(14, day: 8)]).isEmpty,
                       "an answer for another day doesn't count")
    }

    func testNoTimeNoCard() {
        var errand = Item(title: "Pharmacy")
        errand.importance = .must
        errand.timePrecision = .partOfDay
        errand.partOfDay = .afternoon
        errand.startAt = at(14)
        XCTAssertTrue(cards([errand], style(.loud), at: at(13, 45)).isEmpty)
    }

    func testEveningCardOnlyAfterItsTime() {
        var laundry = Item(title: "Laundry")
        laundry.timePrecision = .day
        laundry.startAt = at(0)
        var dentist = timed("Dentist", hour: 8, minute: 30, day: 10)
        dentist.importance = .must

        XCTAssertTrue(cards([laundry, dentist], style(.loud)).isEmpty, "10 AM: not yet")

        let evening = cards([laundry, dentist], style(.loud), at: at(20, 15))
        XCTAssertEqual(evening.count, 1)
        XCTAssertEqual(evening[0].attributes.kind, .evening)
        XCTAssertEqual(evening[0].state.subtitle, "Still open: Laundry")
        XCTAssertEqual(evening[0].state.lines.count, 1)
        XCTAssertTrue(evening[0].state.lines[0].contains("Dentist"))
        XCTAssertTrue(evening[0].state.lines[0].hasSuffix("· early start"))
        XCTAssertEqual(evening[0].endAt, at(23))

        XCTAssertTrue(cards([laundry, dentist], style(.loud), at: at(23, 30)).isEmpty, "3 hours later: gone")
        XCTAssertTrue(cards([laundry, dentist], style(.dynamic), at: at(20, 15)).isEmpty, "normal in Dynamic")
    }

    func testSameKeyForTheSameStart() {
        let dentist = timed("Dentist", hour: 14)
        XCTAssertEqual(cards([dentist], style(.loud), at: at(13, 40))[0].key,
                       cards([dentist], style(.loud), at: at(13, 50))[0].key)
        var moved = dentist
        moved.startAt = at(14, 10)
        XCTAssertNotEqual(cards([dentist], style(.loud), at: at(13, 50))[0].key,
                          cards([moved], style(.loud), at: at(13, 50))[0].key)
    }

    // MARK: - For the server, while the app is closed

    private func upcoming(_ items: [Item], _ settings: NotificationSettings, at date: Date? = nil) -> [LiveCardPlan.Scheduled] {
        LiveCardPlan.upcoming(items: items, settings: settings, rules: NotificationRules(), now: date ?? now,
                              calendar: calendar)
    }

    func testServerGetsTheNextDayAnHourBefore() {
        let dinner = timed("Dinner", hour: 19)
        let dentist = timed("Dentist", hour: 9, day: 10)  // tomorrow morning
        let nextWeek = timed("Trip", hour: 9, day: 15)
        let later = upcoming([dinner, dentist, nextWeek], style(.loud))
        let items = later.filter { $0.card.attributes.kind != .evening }
        XCTAssertEqual(items.map(\.card.state.title), ["Dinner", "Dentist"])
        XCTAssertEqual(items.map(\.fireAt), [at(18), at(8, day: 10)])
    }

    func testServerGetsTonightsCheckInInLoud() {
        var laundry = Item(title: "Laundry")
        laundry.timePrecision = .day
        laundry.startAt = at(0)
        let evening = upcoming([laundry], style(.loud)).filter { $0.card.attributes.kind == .evening }
        XCTAssertEqual(evening.map(\.fireAt), [at(20)])
        XCTAssertTrue(upcoming([laundry], style(.loud), at: at(21)).filter { $0.card.attributes.kind == .evening }.isEmpty,
                      "already past: the app shows that one itself")
        XCTAssertTrue(upcoming([laundry], style(.dynamic)).isEmpty)
    }

    func testNeverBeforeNow() {
        let soon = timed("Call", hour: 10, minute: 10)
        XCTAssertEqual(upcoming([soon], style(.loud)).first?.fireAt, now)
    }

    // MARK: - A buzz when it starts

    func testBigCardThingsBuzzAtTheStart() {
        let dinner = timed("Dinner", hour: 19)
        var rules = NotificationRules()
        let quiet = NotificationPlanner.plan(items: [dinner], now: now, rules: rules, calendar: calendar)
            .filter { $0.itemID == dinner.id && $0.kind == .reminder }
        XCTAssertEqual(quiet.map(\.fireDate), [at(18, 30)])

        rules.startPing = style(.loud).bigGroups
        let loud = NotificationPlanner.plan(items: [dinner], now: now, rules: rules, calendar: calendar)
            .filter { $0.itemID == dinner.id && $0.kind == .reminder }
        XCTAssertEqual(loud.map(\.fireDate), [at(18, 30), at(19)])
        XCTAssertTrue(loud[1].body.hasPrefix("Now · "))
    }
}
