import XCTest
@testable import Wait

/// Linked, part 3: habits that log themselves, the lines on Home and the night before.
final class LinkedHomeTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func plan(_ day: Int, _ title: String = "Mom's birthday brunch") -> Item {
        var item = Item.on(day, title)
        item.kind = .plan
        return item
    }

    private func store() throws -> ItemStore {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let suite = "LinkedHomeTests-\(UUID().uuidString)"
        store.linkDefaults = UserDefaults(suiteName: suite)!
        return store
    }

    func testRowLines() {
        let brunch = plan(24)
        var cake = Item(title: "Order the cake")
        var table = Item(title: "Book a table")
        table.status = .done
        let links = [ThingLink(from: .item(cake.id), to: .item(brunch.id)),
                     ThingLink(from: .item(table.id), to: .item(brunch.id))]
        XCTAssertEqual(Links.rowLine(for: brunch, links: links, items: [brunch, cake, table]), "🔗 1 of 2 ready")
        XCTAssertEqual(Links.rowLine(for: cake, links: links, items: [brunch, cake, table]), "🔗 For Mom's birthday brunch")
        cake.status = .done
        XCTAssertEqual(Links.rowLine(for: brunch, links: links, items: [brunch, cake, table]), "🔗 All 2 ready")
        XCTAssertNil(Links.rowLine(for: Item(title: "Alone"), links: links, items: [brunch, cake, table]))
        XCTAssertNil(Links.stillOpen(for: brunch, links: links, items: [brunch, cake, table]))
        cake.status = .open
        XCTAssertEqual(Links.stillOpen(for: brunch, links: links, items: [brunch, cake, table]), "1 to-do still open")
    }

    func testALinkedHabitLogsOnceAndUndoTakesOnlyThatBack() throws {
        let store = try store()
        let brunch = plan(9, "Lunch with Mom")
        store.add(brunch)
        let habit = try XCTUnwrap(store.addHabit(name: "Call Mom", emoji: "📞", perWeek: 2))
        store.link(.habit(habit.id), with: .item(brunch.id))

        store.complete(try XCTUnwrap(store.items.first { $0.id == brunch.id }))
        XCTAssertEqual(store.checkedDays(habit).count, 1, "logged once")
        store.reopen(try XCTUnwrap(store.items.first { $0.id == brunch.id }))
        XCTAssertTrue(store.checkedDays(habit).isEmpty, "undoing the plan undoes its log")
    }

    func testADayILoggedMyselfStays() throws {
        let store = try store()
        let brunch = plan(9, "Lunch with Mom")
        store.add(brunch)
        let habit = try XCTUnwrap(store.addHabit(name: "Call Mom", emoji: "📞", perWeek: 2))
        store.link(.habit(habit.id), with: .item(brunch.id))
        store.setCheck(habit, on: try XCTUnwrap(brunch.startAt), checked: true, calendar: calendar)

        store.complete(try XCTUnwrap(store.items.first { $0.id == brunch.id }))
        store.reopen(try XCTUnwrap(store.items.first { $0.id == brunch.id }))
        XCTAssertEqual(store.checkedDays(habit).count, 1, "my own log stays")
    }
}
