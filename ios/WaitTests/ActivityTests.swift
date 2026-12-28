import XCTest
@testable import Wait

/// The bell's history: what opens what, which chip it's under, Today / This week / Earlier, and the dots.
final class ActivityTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private lazy var now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 15))!

    private func item(_ id: String, daysAgo: Double = 0, group: String? = nil, plan: String? = nil, ask: String? = nil,
                      from: String? = "angel", mine: Bool = false) -> ActivityItem {
        let at = now.addingTimeInterval(-daysAgo * 86_400)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return ActivityItem(id: id, at: formatter.string(from: at), title: id, body: "", groupId: group, planId: plan,
                            askId: ask, from: from.map { ActivityItem.From(id: $0, name: "Angel") }, mine: mine)
    }

    func testTheServersLinesDecode() throws {
        let json = #"{"items":[{"id":"a1","at":"2026-12-28T03:00:00.000Z","title":"🏆 Angel is in","body":"Gym","groupId":"challenge:c1","from":{"id":"angel","name":"Angel"},"mine":false},{"id":"a2","at":"2026-12-27T03:00:00Z","title":"🏆 You joined Gym","body":"Goal 3","mine":true}]}"#
        struct Response: Decodable { let items: [ActivityItem] }
        let items = try JSONDecoder().decode(Response.self, from: Data(json.utf8)).items
        XCTAssertEqual(items.map(\.title), ["🏆 Angel is in", "🏆 You joined Gym"])
        XCTAssertEqual(items[0].from?.name, "Angel")
        XCTAssertTrue(items[1].mine)
        XCTAssertNotEqual(items[0].date, .distantPast)
        XCTAssertNotEqual(items[1].date, .distantPast, "With or without fractions")
    }

    func testEachLineOpensWhatItsAbout() {
        let lists: Set<String> = ["groceries"]
        let things: Set<String> = ["dinner", "dog-food"]
        XCTAssertEqual(ActivityHistory.link(item("c", group: "challenge:c1"), listIds: lists, itemIds: things), .challenge("c1"))
        XCTAssertEqual(ActivityHistory.link(item("p", plan: "p1"), listIds: lists, itemIds: things), .plan("p1"))
        XCTAssertEqual(ActivityHistory.link(item("l", group: "groceries"), listIds: lists, itemIds: things), .list("groceries"))
        XCTAssertEqual(ActivityHistory.link(item("e", group: "dinner"), listIds: lists, itemIds: things), .item("dinner"))
        XCTAssertNil(ActivityHistory.link(item("gone", group: "a-list-i-left"), listIds: lists, itemIds: things))
        XCTAssertNil(ActivityHistory.link(item("nudge"), listIds: lists, itemIds: things))
        XCTAssertEqual(ActivityHistory.link(item("todo", ask: "dog-food"), listIds: lists, itemIds: things), .item("dog-food"))
        XCTAssertNil(ActivityHistory.link(item("not yet", ask: "waiting"), listIds: lists, itemIds: things),
                     "Not said yes yet: it waits on top instead")
        XCTAssertEqual(ActivityHistory.filter(item("todo", ask: "dog-food"), listIds: lists), .friends)
    }

    func testChipsSortItOut() {
        let lists: Set<String> = ["groceries"]
        XCTAssertEqual(ActivityHistory.filter(item("c", group: "challenge:c1"), listIds: lists), .challenges)
        XCTAssertEqual(ActivityHistory.filter(item("p", plan: "p1"), listIds: lists), .plans)
        XCTAssertEqual(ActivityHistory.filter(item("l", group: "groceries"), listIds: lists), .lists)
        XCTAssertEqual(ActivityHistory.filter(item("e", group: "dinner"), listIds: lists), .plans)
        XCTAssertEqual(ActivityHistory.filter(item("request"), listIds: lists), .friends)
        XCTAssertTrue(ActivityHistory.shows(.all, item("c", group: "challenge:c1"), listIds: lists))
        XCTAssertFalse(ActivityHistory.shows(.lists, item("c", group: "challenge:c1"), listIds: lists))
    }

    func testTodayThisWeekEarlierNewestFirst() {
        let items = [item("week", daysAgo: 3), item("old", daysAgo: 12), item("now", daysAgo: 0.01), item("earlier today", daysAgo: 0.2)]
        let sections = ActivityHistory.sections(items, now: now, calendar: calendar)
        XCTAssertEqual(sections.map(\.section), [.today, .thisWeek, .earlier])
        XCTAssertEqual(sections.map { $0.rows.map(\.id) }, [["now", "earlier today"], ["week"], ["old"]])
    }

    func testDotsOnlyForWhatsNewAndNeverTheFirstTime() {
        let defaults = UserDefaults(suiteName: "ActivityTests")!
        defaults.removePersistentDomain(forName: "ActivityTests")
        let fresh = item("fresh", daysAgo: 0.01)
        XCTAssertFalse(ActivityHistory.isNew(fresh, seenAt: ActivityHistory.seenAt(defaults)), "Updating the app doesn't dot a month of history")
        ActivityHistory.markSeen(now.addingTimeInterval(-3_600), defaults)
        XCTAssertTrue(ActivityHistory.isNew(fresh, seenAt: ActivityHistory.seenAt(defaults)))
        XCTAssertFalse(ActivityHistory.isNew(item("older", daysAgo: 1), seenAt: ActivityHistory.seenAt(defaults)))
        XCTAssertFalse(ActivityHistory.isNew(item("mine", daysAgo: 0.01, mine: true), seenAt: ActivityHistory.seenAt(defaults)), "My own steps")
        defaults.removePersistentDomain(forName: "ActivityTests")
    }
}
