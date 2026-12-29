import XCTest
@testable import Wait

/// Linked in the chat: refs both ways, what a reply links or takes off, asks, and Undo.
final class CaptureLinkedTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.date(2026, 12, 9, 10)

    private func captured(_ title: String, kind: String = "task", date: String = "") -> CapturedItem {
        CapturedItem(
            title: title, kind: kind, importance: "nice", firmness: "flexible",
            precision: date.isEmpty ? "none" : "day", date: date, time: "", endDate: "", endTime: "",
            partOfDay: "", waitingOn: "", note: "")
    }

    private func brunch() -> Item {
        var item = Item.on(24, "Mom's birthday brunch")
        item.kind = .plan
        return item
    }

    func testOneMessageMakesThePlanAndLinksTheRest() {
        let gifts = ItemList(name: "Gift ideas for Mom")
        var lists = ListContext()
        lists.lists = ["l1": gifts]
        let plan = CaptureService.Plan(
            actions: [
                CaptureAction(type: .create, item: captured("Mom's birthday brunch", kind: "plan", date: "2026-12-24")),
                CaptureAction(type: .create, item: captured("Book a table")),
                CaptureAction(type: .create, item: captured("Order the cake")),
            ],
            summary: "Added the brunch with its 2 to-dos and the gift list.", question: "",
            linkActions: [
                LinkActionWire(type: .link, a: "a1", b: "a0"),
                LinkActionWire(type: .link, a: "a2", b: "a0"),
                LinkActionWire(type: .link, a: "l1", b: "a0"),
            ])
        let result = CaptureMapper.result(of: plan, context: [:], lists: lists, now: now, calendar: calendar)
        let plans = result.created.filter { $0.kind == .plan }
        XCTAssertEqual(plans.count, 1)
        let brunchId = plans[0].id
        XCTAssertEqual(result.linkChanges.count, 3)
        XCTAssertTrue(result.linkChanges.allSatisfy { $0.before == nil && $0.after.toId == brunchId })
        XCTAssertTrue(result.linkChanges.contains { $0.after.fromKind == .list && $0.after.fromId == gifts.id })
        XCTAssertFalse(result.isEmpty)
    }

    func testAToDoIsForOnePlanAndUnlinkTakesOff() {
        let party = brunch()
        var maya = Item.on(20, "Maya's party")
        maya.kind = .plan
        let cake = Item(title: "Order the cake")
        let old = ThingLink(from: .item(cake.id), to: .item(maya.id))
        let gifts = ItemList(name: "Gift ideas")
        let giftLink = ThingLink(from: .list(gifts.id), to: .item(party.id))
        var lists = ListContext()
        lists.lists = ["l1": gifts]
        let plan = CaptureService.Plan(
            actions: [], summary: "", question: "",
            linkActions: [
                LinkActionWire(type: .link, a: "i3", b: "i1"),
                LinkActionWire(type: .unlink, a: "l1", b: "i1"),
            ])
        let result = CaptureMapper.result(
            of: plan, context: ["i1": party, "i2": maya, "i3": cake], lists: lists,
            links: [old, giftLink], now: now, calendar: calendar)
        let removed = result.linkChanges.filter(\.isRemoval).map(\.after.id)
        XCTAssertEqual(Set(removed), [old.id, giftLink.id], "the old plan's link and the list's go")
        XCTAssertTrue(result.linkChanges.contains { !$0.isRemoval && $0.after.fromId == cake.id && $0.after.toId == party.id })
    }

    func testAnAskLinksNothingAndThinkingLinksNothing() {
        let party = brunch()
        var plan = CaptureService.Plan(
            actions: [CaptureAction(type: .create, item: captured("Buy candles", date: "2026-12-22"))],
            summary: "", question: "",
            linkActions: [LinkActionWire(type: .ask, a: "a0", b: "i1")])
        var result = CaptureMapper.result(of: plan, context: ["i1": party], now: now, calendar: calendar)
        XCTAssertTrue(result.linkChanges.isEmpty)
        XCTAssertEqual(result.linkAsks.map(\.other), [.item(party.id)])

        plan.thinking = true
        plan.linkActions = [LinkActionWire(type: .link, a: "a0", b: "i1")]
        result = CaptureMapper.result(of: plan, context: ["i1": party], now: now, calendar: calendar)
        XCTAssertTrue(result.linkChanges.isEmpty, "a proposal links nothing until Add these")
    }

    func testRefsAndDeclinedPairs() {
        let party = brunch()
        let cake = Item(title: "Order the cake")
        let habit = Habit(name: "Call Mom", emoji: "📞", perWeek: 2)
        var habits = HabitContext()
        habits.habits = ["h1": habit]
        let refs = LinkRefs(context: ["i1": party, "i2": cake], lists: ListContext(), habits: habits)
        let links = [ThingLink(from: .item(cake.id), to: .item(party.id)), ThingLink(from: .habit(habit.id), to: .item(party.id))]
        XCTAssertEqual(refs.linked(to: party, links: links).map(Set.init), ["i2", "h1"])
        XCTAssertNil(refs.linked(to: Item(title: "Other"), links: links))
        XCTAssertEqual(refs.declined([LinkDeclines.pair(.item(party.id), .item(cake.id))]), ["i1 i2"])
    }

    func testUndoTakesTheChatsLinksBack() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let party = brunch()
        let gifts = store.createList(name: "Gift ideas")
        store.add(party)
        var lists = ListContext()
        lists.lists = ["l1": gifts]
        let plan = CaptureService.Plan(
            actions: [CaptureAction(type: .create, item: captured("Order the cake"))], summary: "", question: "",
            linkActions: [LinkActionWire(type: .link, a: "a0", b: "i1"), LinkActionWire(type: .link, a: "l1", b: "i1")])
        let result = CaptureMapper.result(of: plan, context: ["i1": party], lists: lists, links: store.links,
                                          now: now, calendar: calendar)
        store.applyCapture(result)
        XCTAssertEqual(Set(store.linked(to: .item(party.id)).map(\.title)), ["Order the cake", "Gift ideas"])
        store.undoCapture(result)
        XCTAssertTrue(store.linked(to: .item(party.id)).isEmpty)
    }
}
