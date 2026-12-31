import XCTest
@testable import Wait

/// Linked: what goes with what, both ways. Now = Wed Dec 9 2026, 10:00 New York.
final class LinksTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func plan(_ day: Int, _ title: String = "Mom's birthday brunch") -> Item {
        var item = Item.on(day, title)
        item.kind = .plan
        return item
    }

    // MARK: - Pure rules

    func testShowsBothWaysOnceEach() {
        let brunch = ThingLink.End.item("brunch")
        let todo = ThingLink.End.item("cake")
        let list = ThingLink.End.list("gifts")
        var gone = ThingLink(from: .habit("call"), to: brunch)
        gone.deletedAt = now
        let links = [ThingLink(from: todo, to: brunch), ThingLink(from: list, to: brunch), gone]
        XCTAssertEqual(Links.ends(linkedTo: brunch, in: links), [todo, list])
        XCTAssertEqual(Links.ends(linkedTo: list, in: links), [brunch])
        // Only direct links: the cake doesn't see the gift list through the brunch.
        XCTAssertEqual(Links.ends(linkedTo: todo, in: links), [brunch])
    }

    func testDeletedThingsDontShow() {
        var cake = Item(title: "Order the cake")
        cake.deletedAt = now
        let things = Links.resolve([.item(cake.id), .list("missing")], items: [cake], lists: [], entries: [], habits: [])
        XCTAssertTrue(things.isEmpty)
    }

    func testOrderOpenTodosFirstDoneLast() {
        var done = Item.on(8, "Book a table")
        done.status = .done
        let cake = Item.on(11, "Order the cake")
        let undated = Item(title: "Venmo Maya")
        let flowers = plan(12, "Pick up flowers")
        let list = ItemList(name: "Gift ideas")
        let habit = Habit(name: "Call Mom", emoji: "📞", perWeek: 2)
        let sorted = Links.sorted([.habit(habit), .item(done), .item(flowers), .list(list), .item(undated), .item(cake)])
        XCTAssertEqual(sorted.map(\.title), ["Order the cake", "Venmo Maya", "Gift ideas", "Pick up flowers", "Call Mom", "Book a table"])
    }

    func testATodoGoesOnAPlan() {
        let brunch = plan(12)
        let cake = Item(title: "Order the cake")
        let items = [brunch, cake]
        // From the plan's + Link, or from the to-do's Link to…: the to-do is for the plan.
        XCTAssertEqual(Links.direction(screen: .item(brunch.id), picked: .item(cake.id), items: items).from, .item(cake.id))
        XCTAssertEqual(Links.direction(screen: .item(cake.id), picked: .item(brunch.id), items: items).to, .item(brunch.id))
        // A list goes on the plan, whichever side it was linked from.
        XCTAssertEqual(Links.direction(screen: .list("gifts"), picked: .item(brunch.id), items: items).from, .list("gifts"))
    }

    func testATodoIsForOnePlanButAListCanGoOnMany() {
        let cake = ThingLink.End.item("cake")
        let links = [ThingLink(from: cake, to: .item("brunch")), ThingLink(from: .list("gifts"), to: .item("brunch"))]
        XCTAssertEqual(Links.replaced(byLinking: cake, to: .item("party"), in: links).map(\.toId), ["brunch"])
        XCTAssertTrue(Links.replaced(byLinking: .list("gifts"), to: .item("party"), in: links).isEmpty)
    }

    func testDates() {
        let brunch = plan(12)
        XCTAssertTrue(Links.landsAfter(Item.on(13, "Balloons"), plan: brunch, calendar: calendar))
        XCTAssertFalse(Links.landsAfter(Item.on(12, "Flowers"), plan: brunch, calendar: calendar))
        XCTAssertFalse(Links.landsAfter(Item(title: "Undated"), plan: brunch, calendar: calendar))
        XCTAssertTrue(Links.isPast(plan(8), now: now, calendar: calendar))
        XCTAssertFalse(Links.isPast(plan(9), now: now, calendar: calendar))
    }

    func testMovedBeforeKeepsTheTime() {
        let brunch = plan(12)
        let late = Item.on(14, "Balloons", precision: .exact)
        let moved = Links.movedBefore(late, plan: brunch, now: now, calendar: calendar)
        XCTAssertEqual(moved?.startAt, TestClock.day(11))
        let undated = Links.movedBefore(Item(title: "Wrap the gift"), plan: brunch, now: now, calendar: calendar)
        XCTAssertEqual(undated?.timePrecision, .day)
        XCTAssertEqual(undated?.startAt, TestClock.day(11))
        // The day before is already gone: the plan's own day.
        XCTAssertEqual(Links.movedBefore(late, plan: plan(9), now: now, calendar: calendar)?.startAt, TestClock.day(9))
    }

    func testLeftOpenOnlyOnceThePlanIsFinished() {
        var brunch = plan(12)
        let cake = Item(title: "Order the cake")
        XCTAssertTrue(Links.leftOpen(brunch, children: [cake]).isEmpty)
        brunch.status = .done
        XCTAssertEqual(Links.leftOpen(brunch, children: [cake]).map(\.title), ["Order the cake"])
    }

    func testSearchMatchesEveryWordAnyAccents() {
        XCTAssertTrue(Links.matches("Cumpleaños de Mamá", query: "mama cumple"))
        XCTAssertFalse(Links.matches("Brunch with Maya", query: "mom"))
        XCTAssertTrue(Links.matches("Anything", query: "  "))
    }

    // MARK: - Store

    func testLinkUnlinkAndLinkAgain() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let brunch = plan(12)
        store.add(brunch)
        let cake = try XCTUnwrap(store.addTodo("Order the cake", for: brunch))
        XCTAssertEqual(store.plan(for: cake)?.id, brunch.id)
        XCTAssertEqual(store.linked(to: .item(brunch.id)).map(\.title), ["Order the cake"])

        store.unlink(.item(brunch.id), .item(cake.id))
        XCTAssertNil(store.plan(for: cake))
        XCTAssertTrue(store.items.contains { $0.id == cake.id }, "unlinking never deletes")

        store.link(.item(cake.id), with: .item(brunch.id))
        XCTAssertEqual(store.links.count, 1, "the same link comes back")
        XCTAssertEqual(store.plan(for: cake)?.id, brunch.id)
    }

    func testLinkingToAnotherPlanReplacesTheOldOne() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let brunch = plan(12)
        let party = plan(20, "Party")
        store.add([brunch, party])
        let cake = try XCTUnwrap(store.addTodo("Order the cake", for: brunch))
        store.link(.item(party.id), with: .item(cake.id))
        XCTAssertEqual(store.plan(for: cake)?.id, party.id)
        XCTAssertTrue(store.linked(to: .item(brunch.id)).isEmpty)
    }

    func testPickedEntryShowsOnItsList() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let brunch = plan(12)
        store.add(brunch)
        let list = store.createList(name: "Brunch spots")
        let snooze = try XCTUnwrap(store.addEntry("Snooze", to: list))
        let lupe = try XCTUnwrap(store.addEntry("Cafe Lupe", to: list))
        store.setPickedEntry(snooze, for: brunch.id)
        XCTAssertEqual(store.pickedEntry(for: brunch.id)?.id, snooze.id)
        XCTAssertEqual(store.plannedEntries(of: list).map(\.entry.text), ["Snooze"])
        XCTAssertEqual(store.linkedItemCount(of: list), 1)

        // Another spot: the old one goes back to not planned.
        store.setPickedEntry(lupe, for: brunch.id)
        XCTAssertEqual(store.plannedEntries(of: list).map(\.entry.text), ["Cafe Lupe"])
        store.setPickedEntry(nil, for: brunch.id)
        XCTAssertTrue(store.plannedEntries(of: list).isEmpty)
    }

    func testLinksSync() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let brunch = plan(12)
        store.add(brunch)
        store.link(.list("gifts"), with: .item(brunch.id))
        let pending = store.pendingChanges()
        XCTAssertEqual(pending.links.map(\.toId), [brunch.id])
        store.markSynced(pending)
        XCTAssertTrue(store.pendingChanges().links.isEmpty)

        // From another phone: taken in.
        let other = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        XCTAssertTrue(other.applyRemote(items: [], events: [], links: pending.links))
        XCTAssertEqual(other.links.map(\.fromId), ["gifts"])
    }

    // MARK: - Create and edit screens

    func testDraftAddRemoveAndShown() {
        let saved: [ThingLink.End] = [.list("gifts"), .habit("call")]
        var draft = LinkDraft()
        XCTAssertTrue(draft.isEmpty)
        draft.add(.item("cake"))
        draft.add(.item("cake"))
        draft.remove(.habit("call"))
        XCTAssertEqual(draft.ends(saved: saved), [.list("gifts"), .item("cake")])
        draft.add(.habit("call"))
        XCTAssertTrue(draft.removed.isEmpty, "putting back what I took off undoes it")
        draft.add(.item("late"), movingBefore: true)
        draft.remove(.item("late"))
        XCTAssertFalse(draft.movesBefore.contains(.item("late")))
        draft.addTodo("  ")
        draft.addTodo(" Book a table ")
        XCTAssertEqual(draft.newTodos, ["Book a table"])
        draft.removeTodo(at: 0)
        XCTAssertTrue(draft.newTodos.isEmpty)
    }

    func testNothingIsLinkedUntilSave() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let gifts = store.createList(name: "Gift ideas")
        var draft = LinkDraft()
        draft.add(.list(gifts.id))
        draft.addTodo("Order the cake")
        XCTAssertTrue(store.links.isEmpty, "a draft writes nothing")

        let brunch = plan(12)
        store.add(brunch)
        store.apply(draft, to: .item(brunch.id))
        XCTAssertEqual(Set(store.linked(to: .item(brunch.id)).map(\.title)), ["Gift ideas", "Order the cake"])
        let cake = try XCTUnwrap(store.items.first { $0.title == "Order the cake" })
        XCTAssertEqual(store.plan(for: cake)?.id, brunch.id)
    }

    func testEditScreenRemovesAndMovesBefore() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let brunch = plan(12)
        var late = Item.on(20, "Buy balloons")
        late.kind = .task
        store.add([brunch, late])
        let gifts = store.createList(name: "Gift ideas")
        store.link(.list(gifts.id), with: .item(brunch.id))

        var draft = LinkDraft()
        draft.remove(.list(gifts.id))
        draft.add(.item(late.id), movingBefore: true)
        store.apply(draft, to: .item(brunch.id))

        XCTAssertEqual(store.linked(to: .item(brunch.id)).map(\.title), ["Buy balloons"])
        let moved = try XCTUnwrap(store.items.first { $0.id == late.id })
        XCTAssertFalse(Links.landsAfter(moved, plan: brunch, calendar: calendar), "moved before the plan")
        XCTAssertTrue(store.lists.contains { $0.id == gifts.id }, "unlinking never deletes")
    }

    func testANewHabitsLinksGoToItsRealId() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let brunch = plan(12)
        store.add(brunch)
        var draft = LinkDraft()
        draft.add(.item(brunch.id))
        let habit = try XCTUnwrap(store.addHabit(name: "Call Mom", emoji: "📞", perWeek: 2))
        store.apply(draft, to: .habit(habit.id))
        XCTAssertEqual(store.linked(to: .item(brunch.id)).map(\.title), ["Call Mom"])
    }
}
