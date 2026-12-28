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

    private func item(_ id: String, daysAgo: Double = 0, group: String? = nil, plan: String? = nil,
                      from: String? = "angel", mine: Bool = false) -> ActivityItem {
        let at = now.addingTimeInterval(-daysAgo * 86_400)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return ActivityItem(id: id, at: formatter.string(from: at), title: id, body: "", groupId: group, planId: plan,
                            from: from.map { ActivityItem.From(id: $0, name: "Angel") }, mine: mine)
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
        let events: Set<String> = ["dinner"]
        XCTAssertEqual(Activity.link(item("c", group: "challenge:c1"), listIds: lists, eventIds: events), .challenge("c1"))
        XCTAssertEqual(Activity.link(item("p", plan: "p1"), listIds: lists, eventIds: events), .plan("p1"))
        XCTAssertEqual(Activity.link(item("l", group: "groceries"), listIds: lists, eventIds: events), .list("groceries"))
        XCTAssertEqual(Activity.link(item("e", group: "dinner"), listIds: lists, eventIds: events), .event("dinner"))
        XCTAssertNil(Activity.link(item("gone", group: "a-list-i-left"), listIds: lists, eventIds: events))
        XCTAssertNil(Activity.link(item("nudge"), listIds: lists, eventIds: events))
    }

    func testChipsSortItOut() {
        let lists: Set<String> = ["groceries"]
        XCTAssertEqual(Activity.filter(item("c", group: "challenge:c1"), listIds: lists), .challenges)
        XCTAssertEqual(Activity.filter(item("p", plan: "p1"), listIds: lists), .plans)
        XCTAssertEqual(Activity.filter(item("l", group: "groceries"), listIds: lists), .lists)
        XCTAssertEqual(Activity.filter(item("e", group: "dinner"), listIds: lists), .plans)
        XCTAssertEqual(Activity.filter(item("request"), listIds: lists), .friends)
        XCTAssertTrue(Activity.shows(.all, item("c", group: "challenge:c1"), listIds: lists))
        XCTAssertFalse(Activity.shows(.lists, item("c", group: "challenge:c1"), listIds: lists))
    }

    func testTodayThisWeekEarlierNewestFirst() {
        let items = [item("week", daysAgo: 3), item("old", daysAgo: 12), item("now", daysAgo: 0.01), item("earlier today", daysAgo: 0.2)]
        let sections = Activity.sections(items, now: now, calendar: calendar)
        XCTAssertEqual(sections.map(\.section), [.today, .thisWeek, .earlier])
        XCTAssertEqual(sections.map { $0.rows.map(\.id) }, [["now", "earlier today"], ["week"], ["old"]])
    }

    func testDotsOnlyForWhatsNewAndNeverTheFirstTime() {
        let defaults = UserDefaults(suiteName: "ActivityTests")!
        defaults.removePersistentDomain(forName: "ActivityTests")
        let fresh = item("fresh", daysAgo: 0.01)
        XCTAssertFalse(Activity.isNew(fresh, seenAt: Activity.seenAt(defaults)), "Updating the app doesn't dot a month of history")
        Activity.markSeen(now.addingTimeInterval(-3_600), defaults)
        XCTAssertTrue(Activity.isNew(fresh, seenAt: Activity.seenAt(defaults)))
        XCTAssertFalse(Activity.isNew(item("older", daysAgo: 1), seenAt: Activity.seenAt(defaults)))
        XCTAssertFalse(Activity.isNew(item("mine", daysAgo: 0.01, mine: true), seenAt: Activity.seenAt(defaults)), "My own steps")
        defaults.removePersistentDomain(forName: "ActivityTests")
    }
}
