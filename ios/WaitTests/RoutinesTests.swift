import XCTest
@testable import Wait

/// Routines wait. picks up from my done plans. Now = Wed Dec 9 2026, 10:00 New York.
final class RoutinesTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func plan(_ title: String, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0,
                      with people: [String]? = nil, status: Item.Status = .done) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, month, day, hour, minute)
        item.people = people
        item.status = status
        if status == .done { item.completedAt = item.startAt }
        return item
    }

    private func task(_ title: String, doneOn month: Int, _ day: Int) -> Item {
        var item = Item(title: title)
        item.status = .done
        item.completedAt = TestClock.date(2026, month, day, 18)
        return item
    }

    // MARK: What a plan is

    func testActivitiesFromTitlesAndPlaces() {
        XCTAssertEqual(Routines.activity(plan("Cena con Sam", 12, 1, 20), calendar: calendar), "dinner")
        XCTAssertEqual(Routines.activity(plan("Cocktails", 12, 1, 22), calendar: calendar), "drinks")
        XCTAssertEqual(Routines.activity(plan("Café with Leo", 12, 1, 9), calendar: calendar), "coffee")
        var marlowes = plan("Marlowe's", 12, 1, 10)
        marlowes.place = Place(name: "Marlowe's", address: "", latitude: 0, longitude: 0, category: "restaurant")
        XCTAssertEqual(Routines.activity(marlowes, calendar: calendar), "brunch")
        XCTAssertNil(Routines.activity(plan("Haircut", 12, 1, 16), calendar: calendar))
    }

    // MARK: After dinner, drinks

    func testNoticesDinnerThenDrinks() {
        let items = [
            plan("Dinner at Blue Harbor", 11, 13, 19, with: ["Sam"]), plan("Drinks", 11, 13, 21, 30, with: ["Sam"]),
            plan("Dinner with Sam", 11, 20, 19, 30, with: ["Sam"]), plan("Cocktails", 11, 20, 22, with: ["Sam"]),
            plan("Cena", 12, 4, 20, with: ["Sam"]), plan("Bar", 12, 4, 22, with: ["Sam"]),
            plan("Dinner with Maya", 12, 6, 19, with: ["Maya"]),  // went home after: 3 of 4 is still most
        ]
        let insights = Routines.thenUsually(items, memories: [], now: now, calendar: calendar)
        XCTAssertEqual(insights.map(\.title), ["After dinner with Sam, you usually go for drinks"])
        XCTAssertEqual(insights.first?.kind,
                       .learned(memory: "After dinner with Sam, usually goes for drinks", repeatItem: nil, every: nil))
        XCTAssertTrue(insights.first?.message.hasPrefix("3 of the last 4") ?? false)

        // Twice isn't a pattern yet; and once it's remembered it isn't news.
        XCTAssertTrue(Routines.thenUsually(Array(items.prefix(4)), memories: [], now: now, calendar: calendar).isEmpty)
        let known = Memory(text: "After dinner with Sam, usually goes for drinks", category: .routine)
        XCTAssertTrue(Routines.thenUsually(items, memories: [known], now: now, calendar: calendar).isEmpty)
    }

    func testDinnerAloneMostNightsIsNoPattern() {
        let items = [
            plan("Dinner", 11, 10, 19), plan("Drinks", 11, 10, 21),
            plan("Dinner", 11, 17, 19), plan("Drinks", 11, 17, 21),
            plan("Dinner", 11, 24, 19), plan("Drinks", 11, 24, 21),
            plan("Dinner", 12, 1, 19), plan("Dinner", 12, 2, 19), plan("Dinner", 12, 3, 19),
        ]
        XCTAssertTrue(Routines.thenUsually(items, memories: [], now: now, calendar: calendar).isEmpty)  // 3 of 6
    }

    // MARK: Regulars

    func testNoticesABiweeklyPlanAndOffersToRepeatTheNextOne() {
        let next = plan("Brunch with Maya", 12, 20, 11, status: .open)
        let items = [
            plan("Brunch with Maya", 10, 25, 11), plan("Brunch with Maya", 11, 8, 11, 30),
            plan("brunch with maya", 11, 22, 11), plan("Brunch with Maya", 12, 6, 10, 30),
            next,
        ]
        let insights = Routines.regulars(items, memories: [], now: now, calendar: calendar)
        XCTAssertEqual(insights.map(\.title), ["Brunch with Maya happens about every 2 weeks"])
        XCTAssertEqual(insights.first?.kind, .learned(
            memory: "Brunch with Maya about every 2 weeks, usually Sundays", repeatItem: next, every: 2))
    }

    func testIrregularPlansAreNotRegulars() {
        let items = [plan("Movie night", 10, 1, 20), plan("Movie night", 10, 30, 20), plan("Movie night", 11, 6, 20)]
        XCTAssertTrue(Routines.regulars(items, memories: [], now: now, calendar: calendar).isEmpty)
        XCTAssertNil(Routines.everyWeeks([TestClock.day(1), TestClock.day(8)], calendar: calendar))  // too few
    }

    func testRepeatingPlansAlreadyHaveARoutine() {
        var weekly = (0..<4).map { plan("Yoga", 11, 4 + $0 * 7, 18) }
        for index in weekly.indices { weekly[index].repeatRule = RepeatRule(unit: .week) }
        XCTAssertTrue(Routines.regulars(weekly, memories: [], now: now, calendar: calendar).isEmpty)
    }

    // MARK: Usual day

    func testNoticesTheUsualDayForAToDo() {
        // Sundays Nov 15, 22 and Dec 6; Saturdays Nov 28 and Nov 7.
        let items = [task("Groceries", doneOn: 11, 15), task("Groceries", doneOn: 11, 22),
                     task("Groceries", doneOn: 12, 6), task("Groceries", doneOn: 11, 28),
                     task("Groceries", doneOn: 11, 7)]
        let insights = Routines.usualDays(items, memories: [], now: now, calendar: calendar)
        XCTAssertEqual(insights.map(\.title), [])  // 3 of 5 on Sunday: not "almost always"

        let mostly = Array(items.prefix(4))  // 3 of 4
        let found = Routines.usualDays(mostly, memories: [], now: now, calendar: calendar)
        XCTAssertEqual(found.map(\.title), ["Groceries: usually Sundays"])
        XCTAssertEqual(found.first?.kind,
                       .learned(memory: "Usually does groceries on Sundays", repeatItem: nil, every: nil))
    }

    // MARK: On Home

    func testRoutinesAreDecisionsNotNews() {
        let items = [
            plan("Dinner", 11, 13, 19), plan("Drinks", 11, 13, 21),
            plan("Dinner", 11, 20, 19), plan("Drinks", 11, 20, 21),
            plan("Dinner", 12, 4, 19), plan("Drinks", 12, 4, 21),
        ]
        let insights = Patterns.insights(items: items, events: [], now: now, calendar: calendar)
        XCTAssertEqual(insights.first?.title, "After dinner, you usually go for drinks")
        XCTAssertEqual(insights.first?.isNews, false)
    }

    func testRememberingAndRepeatingFromTheStore() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let defaults = UserDefaults(suiteName: "RoutinesTests")!
        defaults.removePersistentDomain(forName: "RoutinesTests")
        let next = plan("Brunch with Maya", 12, 20, 11, status: .open)
        store.add([plan("Brunch with Maya", 10, 25, 11), plan("Brunch with Maya", 11, 8, 11),
                   plan("Brunch with Maya", 11, 22, 11), next])
        let insight = try XCTUnwrap(store.insights(now: now, calendar: calendar, defaults: defaults).first)

        store.makeRepeat(insight)
        XCTAssertEqual(store.items.first { $0.id == next.id }?.repeatRule, RepeatRule(every: 2, unit: .week))

        store.remember(insight)
        XCTAssertEqual(store.memories.map(\.text), ["Brunch with Maya about every 2 weeks, usually Sundays"])
        XCTAssertEqual(store.memories.first?.category, .routine)
    }
}
