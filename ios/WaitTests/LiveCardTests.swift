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
                       answered: [String: Date] = [:]) -> [LiveCardPlan.Card] {
        LiveCardPlan.cards(items: items, settings: settings, rules: NotificationRules(), now: date ?? now,
                           answered: answered, calendar: calendar)
    }

    func testLoudGivesPlansACard() {
        var dentist = timed("Dentist", hour: 14)
        dentist.location = "Smile Dental"
        let shown = cards([dentist], style(.loud))
        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown[0].attributes.kind, .plan)
        XCTAssertEqual(shown[0].state.title, "Dentist")
        XCTAssertTrue(shown[0].state.subtitle.hasSuffix("· Smile Dental"))
        XCTAssertEqual(shown[0].state.start, at(14))
        XCTAssertEqual(shown[0].endAt, at(14, 30))
    }

    func testDemureNeverDoes() {
        XCTAssertTrue(cards([timed("Dentist", hour: 14)], style(.demure)).isEmpty)
    }

    func testDynamicOnlyForMustDos() {
        var rent = timed("Pay rent", hour: 12, kind: .task)
        rent.importance = .must
        let lunch = timed("Lunch", hour: 12)
        let shown = cards([rent, lunch], style(.dynamic))
        XCTAssertEqual(shown.map(\.state.title), ["Pay rent"])
        XCTAssertEqual(shown[0].attributes.kind, .todo)
    }

    func testOnlyWithinEightHoursAndUntilHalfAnHourAfter() {
        let later = timed("Late dinner", hour: 19)  // 9 hours away
        let tomorrow = timed("Brunch", hour: 11, day: 10)
        let started = timed("Standup", hour: 9, minute: 45)  // 15 min ago: still showing "Now"
        let over = timed("Gym", hour: 9)  // an hour ago
        XCTAssertEqual(cards([later, tomorrow, started, over], style(.loud)).map(\.state.title), ["Standup"])
    }

    func testAtMostTwoSoonestFirst() {
        let items = [timed("C", hour: 15), timed("A", hour: 11), timed("B", hour: 13)]
        XCTAssertEqual(cards(items, style(.loud)).map(\.state.title), ["A", "B"])
    }

    func testAnsweredOrDoneGoesAway() {
        let dentist = timed("Dentist", hour: 14)
        XCTAssertTrue(cards([dentist], style(.loud), answered: [dentist.id: at(14)]).isEmpty, "On my way")
        var done = dentist
        done.status = .done
        XCTAssertTrue(cards([done], style(.loud)).isEmpty)
        XCTAssertFalse(cards([dentist], style(.loud), answered: [dentist.id: at(14, day: 8)]).isEmpty,
                       "an answer for another day doesn't count")
    }

    func testNoTimeNoCard() {
        var errand = Item(title: "Pharmacy")
        errand.importance = .must
        errand.timePrecision = .partOfDay
        errand.partOfDay = .afternoon
        errand.startAt = at(14)
        XCTAssertTrue(cards([errand], style(.loud)).isEmpty)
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
        XCTAssertEqual(cards([dentist], style(.loud))[0].key, cards([dentist], style(.loud), at: at(11))[0].key)
        var moved = dentist
        moved.startAt = at(15)
        XCTAssertNotEqual(cards([dentist], style(.loud))[0].key, cards([moved], style(.loud))[0].key)
    }

    // MARK: - For the server, while the app is closed

    private func upcoming(_ items: [Item], _ settings: NotificationSettings, at date: Date? = nil) -> [LiveCardPlan.Scheduled] {
        LiveCardPlan.upcoming(items: items, settings: settings, rules: NotificationRules(), now: date ?? now,
                              calendar: calendar)
    }

    func testServerGetsTheNextDayWithTheFirstHeadsUp() {
        let dinner = timed("Dinner", hour: 19)           // In between: 30 min heads-up
        var dentist = timed("Dentist", hour: 9, day: 10)  // tomorrow morning
        dentist.reminders = ReminderChoice(nightBefore: true, minutesBefore: [60, 10])
        let nextWeek = timed("Trip", hour: 9, day: 15)
        let later = upcoming([dinner, dentist, nextWeek], style(.loud))
        let items = later.filter { $0.card.attributes.kind != .evening }
        XCTAssertEqual(items.map(\.card.state.title), ["Dinner", "Dentist"])
        XCTAssertEqual(items.map(\.fireAt), [at(18, 30), at(8, day: 10)])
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
}
