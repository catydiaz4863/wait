import XCTest
@testable import Wait

/// My places: what a stay at a tagged place does (and that passing by does nothing).
final class VisitsTests: XCTestCase {
    private let spot = Place(name: "Gym", address: "1 Main St", latitude: 30.26, longitude: -87.74)
    private let gymHabit = Habit(name: "Gym", emoji: "🏋️", perWeek: 3)
    private let groceries = ItemList(name: "Groceries", kind: .shopping)

    private func gym(_ mode: MyPlace.Mode = .ask) -> MyPlace {
        MyPlace(name: "the gym", emoji: "🏋️", place: spot, habitId: gymHabit.id, mode: mode)
    }

    private func entry(_ text: String, at store: String?, done: Bool = false, on list: ItemList? = nil) -> ListEntry {
        var entry = ListEntry(listId: (list ?? groceries).id, text: text, store: store)
        entry.isDone = done
        return entry
    }

    func testAskingAtTheGymAfterAStay() {
        let place = gym()
        let nudges = Visits.arrival(at: place, habits: [gymHabit], loggedToday: [], lists: [], entries: [])
        XCTAssertEqual(nudges.count, 1)
        XCTAssertEqual(nudges.first?.kind, .habit)
        XCTAssertEqual(nudges.first?.after, 20 * 60)
        XCTAssertEqual(nudges.first?.title, "🏋️ At the gym?")
        XCTAssertEqual(nudges.first?.body, "Log Gym for today?")
        XCTAssertEqual(nudges.first?.habitId, gymHabit.id)
        XCTAssertEqual(nudges.first?.id(for: place), "visit.\(place.id).habit")
    }

    func testNoAskWhenAlreadyLoggedOrWhenItLogsByItself() {
        XCTAssertTrue(Visits.arrival(at: gym(), habits: [gymHabit], loggedToday: [gymHabit.id],
                                     lists: [], entries: []).isEmpty)
        XCTAssertTrue(Visits.arrival(at: gym(.auto), habits: [gymHabit], loggedToday: [],
                                     lists: [], entries: []).isEmpty)
    }

    func testLogsByItselfOnlyAfterARealStay() {
        let place = gym(.auto)
        XCTAssertNil(Visits.autoLog(at: place, stayed: 5 * 60, habits: [gymHabit], loggedToday: []))  // drove past
        XCTAssertEqual(Visits.autoLog(at: place, stayed: 45 * 60, habits: [gymHabit], loggedToday: [])?.id, gymHabit.id)
        XCTAssertNil(Visits.autoLog(at: place, stayed: 45 * 60, habits: [gymHabit], loggedToday: [gymHabit.id]))
        XCTAssertNil(Visits.autoLog(at: gym(.ask), stayed: 45 * 60, habits: [gymHabit], loggedToday: []))
    }

    func testWhatToBuyAtThisStoreOnly() {
        var freshmart = MyPlace(name: "FreshMart on 45th", emoji: "🛒", place: spot)
        freshmart.store = "FreshMart"
        let ideas = ItemList(name: "Gift ideas", kind: .ideas)
        let entries = [
            entry("Eggs", at: "Fresh-Mart"),
            entry("Tortillas", at: "freshmart"),
            entry("Milk", at: "FreshMart", done: true),
            entry("Conditioner", at: "Target"),
            entry("Candle", at: "FreshMart", on: ideas),
        ]
        let nudges = Visits.arrival(at: freshmart, habits: [], loggedToday: [], lists: [groceries, ideas], entries: entries)
        XCTAssertEqual(nudges.count, 1)
        XCTAssertEqual(nudges.first?.kind, .store)
        XCTAssertEqual(nudges.first?.after, 3 * 60)
        XCTAssertEqual(nudges.first?.title, "🛒 At FreshMart")
        XCTAssertEqual(nudges.first?.body, "Don't forget: Eggs, Tortillas")

        // Nothing on the list for it: nothing at all.
        XCTAssertTrue(Visits.arrival(at: freshmart, habits: [], loggedToday: [], lists: [groceries],
                                     entries: [entry("Conditioner", at: "Target")]).isEmpty)
    }

    func testATaskHereRemindsAndNeverChecksItself() {
        let heb = MyPlace(name: "HEB", emoji: "🛒", place: spot)
        var pickup = Item(title: "Pick up curbside order")
        pickup.location = "HEB"
        pickup.startAt = TestClock.date(2026, 12, 10, 9)
        pickup.timePrecision = .exact
        var later = Item(title: "Return the cooler")
        later.location = "HEB"
        later.startAt = TestClock.date(2026, 12, 20, 9)
        later.timePrecision = .exact
        let elsewhere = Item(title: "Call mom")
        let now = TestClock.date(2026, 12, 10, 12)

        let nudges = Visits.arrival(at: heb, habits: [], loggedToday: [], lists: [], entries: [],
                                    items: [pickup, later, elsewhere], now: now, calendar: TestClock.calendar)
        XCTAssertEqual(nudges.count, 1)
        XCTAssertEqual(nudges.first?.kind, .task)
        XCTAssertEqual(nudges.first?.title, "📍 At HEB")
        XCTAssertEqual(nudges.first?.body, "Pick up curbside order")
        XCTAssertEqual(nudges.first?.itemId, pickup.id)  // Done / Not now act on it
    }

    func testATaskAtTheStoreBringsTheListAlong() {
        var heb = MyPlace(name: "HEB", emoji: "🛒", place: spot)
        heb.store = "HEB"
        var pickup = Item(title: "Pick up curbside order")
        pickup.place = Place(name: "H-E-B", address: "", latitude: 30.2601, longitude: -87.7401)
        let nudges = Visits.arrival(at: heb, habits: [], loggedToday: [], lists: [groceries],
                                    entries: [entry("Eggs", at: "HEB")], items: [pickup],
                                    now: TestClock.date(2026, 12, 10, 12), calendar: TestClock.calendar)
        XCTAssertEqual(nudges.map(\.kind), [.task])
        XCTAssertEqual(nudges.first?.title, "🛒 At HEB")
        XCTAssertEqual(nudges.first?.body, "Pick up curbside order\nYour list: Eggs")
    }

    func testMyPlacesAreKeptOnThePhone() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "VisitsTests"))
        defaults.removePersistentDomain(forName: "VisitsTests")
        XCTAssertTrue(MyPlaces.load(defaults).isEmpty)
        let place = gym(.auto)
        MyPlaces.save([place], defaults)
        XCTAssertEqual(MyPlaces.load(defaults), [place])
        MyPlaces.save(Array(repeating: gym(), count: 25), defaults)
        XCTAssertEqual(MyPlaces.load(defaults).count, MyPlace.limit)
    }

    func testLoggingFromANotificationOnlyOnce() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let habit = try XCTUnwrap(store.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3))
        XCTAssertTrue(store.setCheck(habit, on: Date(), checked: true))
        XCTAssertFalse(store.setCheck(habit, on: Date(), checked: true))  // already logged
        XCTAssertEqual(store.progress(habit).thisWeek, 1)
        XCTAssertTrue(store.setCheck(habit, on: Date(), checked: false))  // Undo
        XCTAssertEqual(store.progress(habit).thisWeek, 0)
    }

    // MARK: - Stores on a list

    private func freshmart() -> MyPlace {
        MyPlace(name: "FreshMart on Maple", emoji: "🛒",
                place: Place(name: "Fresh-Mart", address: "2400 S Elm", latitude: 30.24, longitude: -87.75))
    }

    func testAnyStoreOnTheListBringsUpTheWholeList() {
        var list = groceries
        list.stores = ["Fresh-Mart", "Costco"]
        let entries = [
            entry("Eggs", at: nil, on: list),
            entry("Paper towels", at: "Costco", on: list),  // fine to grab here too
            entry("Milk", at: nil, done: true, on: list),
        ]
        let toBuy = Visits.shopping(at: freshmart(), lists: [list], entries: entries)
        XCTAssertEqual(toBuy.map(\.text), ["Eggs", "Paper towels"])

        let nudge = Visits.arrival(at: freshmart(), habits: [], loggedToday: [], lists: [list], entries: entries).first
        XCTAssertEqual(nudge?.kind, .store)
        XCTAssertEqual(nudge?.title, "🛒 At Fresh-Mart")
    }

    func testAListWithoutThisStoreStaysQuiet() {
        var list = groceries
        list.stores = ["Costco"]
        XCTAssertTrue(Visits.shopping(at: freshmart(), lists: [list], entries: [entry("Eggs", at: nil, on: list)]).isEmpty)
        XCTAssertTrue(Visits.shopping(at: gym(), lists: [list], entries: [entry("Eggs", at: nil, on: list)]).isEmpty)
    }

    func testStoresNotInMyPlacesAreFlagged() {
        var list = groceries
        list.stores = ["FreshMart", "Costco"]
        XCTAssertEqual(Visits.untagged(list, places: [freshmart(), gym()]), ["Costco"])
    }
}
