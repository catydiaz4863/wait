import XCTest
@testable import Wait

/// Lists meeting plans: errands, packing, "how was it?", and suggestions from capture.
final class PlanLinksTests: XCTestCase {
    private var store: ItemStore!
    private let now = TestClock.now

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty(), calendar: TestClock.calendar)
    }

    private func plan(_ title: String, at location: String? = nil) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.location = location
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, 9, 17)
        return item
    }

    func testMentionsWholeWordsOnly() {
        XCTAssertTrue(PlanLinks.mentions("Target", in: "Target run"))
        XCTAssertTrue(PlanLinks.mentions("target", in: "go to TARGET after work"))
        XCTAssertFalse(PlanLinks.mentions("Target", in: "targeted ads"))
        XCTAssertTrue(PlanLinks.mentions("Lucía", in: "dinner at Lucia"))
    }

    func testErrandsAtAStore() {
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        store.addEntry("Conditioner", to: groceries, store: "Target")
        store.addEntry("Eggs", to: groceries)
        store.addEntry("Bread", to: groceries, store: "Trader Joe's")

        let atTarget = PlanLinks.errands(for: plan("Target run"), lists: store.lists, entries: store.entries)
        XCTAssertEqual(atTarget.first?.entries.map(\.text), ["Conditioner", "Eggs"])  // not the Trader Joe's bread

        let run = PlanLinks.errands(for: plan("Doing a Target run"), lists: store.lists, entries: store.entries)
        XCTAssertEqual(run.first?.entries.count, 2)

        let jog = PlanLinks.errands(for: plan("Morning run"), lists: store.lists, entries: store.entries)
        XCTAssertTrue(jog.isEmpty)

        let shopping = PlanLinks.errands(for: plan("Grocery shopping"), lists: store.lists, entries: store.entries)
        XCTAssertEqual(shopping.first?.entries.map(\.text), ["Eggs"])  // not the Trader Joe's or Target things

        let dinner = PlanLinks.errands(for: plan("Dinner with Ana"), lists: store.lists, entries: store.entries)
        XCTAssertTrue(dinner.isEmpty)
    }

    func testErrandsShowUpInTheHeadsUp() {
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        store.addEntry("Conditioner", to: groceries, store: "Target")
        let planned = NotificationPlanner.plan(
            items: [plan("Errands", at: "Target, Atlantic Ave")], now: now, calendar: TestClock.calendar,
            lists: store.lists, entries: store.entries)
        let reminder = planned.first { $0.kind == .reminder }
        XCTAssertEqual(reminder?.body.contains("While you're there: Conditioner"), true)
    }

    func testPackingBeforeATrip() {
        let packing = store.createList(name: "Packing", kind: .packing)
        store.addEntry("Charger", to: packing)
        store.addEntry("Passport", to: packing)
        var trip = Item(title: "Miami trip")
        trip.kind = .plan
        trip.timePrecision = .range
        trip.startAt = TestClock.day(12)
        trip.endAt = TestClock.day(14)

        XCTAssertEqual(PlanLinks.packing(for: trip, lists: store.lists, entries: store.entries)?.entries.count, 2)
        XCTAssertNil(PlanLinks.packing(for: plan("Dinner"), lists: store.lists, entries: store.entries))

        let planned = NotificationPlanner.plan(
            items: [trip], now: now, calendar: TestClock.calendar, lists: store.lists, entries: store.entries)
        let nudge = planned.first { $0.id.contains("pack.") }
        XCTAssertEqual(nudge?.fireDate, TestClock.date(2026, 12, 11, 19))
        XCTAssertEqual(nudge?.title, "Pack for Miami trip?")
    }

    func testHowWasItThenFavorites() {
        let toTry = store.createList(name: "Restaurants to try", kind: .places)
        store.addEntry("Ramen Ishida", to: toTry, note: "late night")
        var dinner = plan("Dinner", at: "Ramen Ishida")
        dinner.status = .done
        dinner.completedAt = TestClock.date(2026, 12, 8, 21)
        store.add(dinner)

        let visits = PlanLinks.visits(items: store.items, lists: store.lists, entries: store.entries, now: now, calendar: TestClock.calendar)
        XCTAssertEqual(visits.map(\.entry.text), ["Ramen Ishida"])

        store.finishVisit(visits[0], loved: true)
        let favorites = store.lists.first { $0.name == "Favorites" }
        XCTAssertEqual(favorites?.kind, .places)
        XCTAssertEqual(store.entries.filter { $0.listId == favorites?.id }.map(\.text), ["Ramen Ishida"])
        XCTAssertEqual(store.entries.first { $0.listId == toTry.id }?.isDone, true)
        XCTAssertTrue(PlanLinks.visits(items: store.items, lists: store.lists, entries: store.entries, now: now, calendar: TestClock.calendar).isEmpty)
    }

    func testCaptureSuggestionsPointAtThePlan() {
        let toTry = store.createList(name: "Restaurants to try", kind: .places)
        store.addEntry("Sunday in Brooklyn", to: toTry, note: "brunch")
        let lists = ListContext.build(lists: store.lists, entries: store.entries)
        XCTAssertEqual(lists.wire.first?.entries.first?.note, "brunch")

        let brunch = CapturedItem(
            title: "Brunch with Ana", kind: "plan", importance: "nice", firmness: "flexible", precision: "exact",
            date: "2026-12-13", time: "11:00", endDate: "", endTime: "", partOfDay: "", waitingOn: "", note: "")
        let capture = CaptureService.Plan(
            actions: [CaptureAction(type: .create, item: brunch)], summary: "", question: "",
            suggestions: [SuggestionWire(action: 0, entryRef: "e1", reason: "on your to-try list"),
                          SuggestionWire(action: 3, entryRef: "e1"),   // no such action
                          SuggestionWire(action: 0, entryRef: "e9")])  // no such entry
        let result = CaptureMapper.result(
            of: capture, context: [:], lists: lists, existingLists: store.lists, now: now, calendar: TestClock.calendar)

        XCTAssertEqual(result.suggestions.count, 1)
        XCTAssertEqual(result.suggestions.first?.itemId, result.created.first?.id)
        XCTAssertEqual(result.suggestions.first?.entry.text, "Sunday in Brooklyn")

        store.applyCapture(result)
        store.choose(result.suggestions[0])
        XCTAssertEqual(store.items.first?.location, "Sunday in Brooklyn")
    }

    func testHowWasItWithoutMarkingItDone() {
        let toTry = store.createList(name: "Restaurants to try", kind: .places)
        store.addEntry("Lucia's", to: toTry)  // typed with a straight apostrophe
        store.addEntry("Los Mariscos", to: toTry)
        var dinner = plan("Dinner with Ana", at: "Lucia’s, 12 Bond St")  // curly, from the keyboard
        dinner.startAt = TestClock.date(2026, 12, 8, 19)
        var tacos = plan("Tacos", at: "Los Mariscos")
        tacos.startAt = TestClock.date(2026, 12, 10, 19)  // tomorrow: not yet
        store.add([dinner, tacos])

        let visits = PlanLinks.visits(
            items: store.items, lists: store.lists, entries: store.entries, now: now, calendar: TestClock.calendar)
        XCTAssertEqual(visits.map(\.entry.text), ["Lucia's"])

        store.finishVisit(visits[0], loved: false)
        XCTAssertEqual(store.items.first { $0.id == dinner.id }?.status, .done)
        XCTAssertEqual(store.entries.first { $0.text == "Lucia's" }?.isDone, true)
    }

    func testPlaceInsideTheEntry() {
        let dinner = plan("Dinner", at: "Los Mariscos")
        XCTAssertTrue(PlanLinks.isAt("Los Mariscos (Chelsea Market)", dinner))
        XCTAssertFalse(PlanLinks.isAt("Ramen Ishida", dinner))
    }
}
