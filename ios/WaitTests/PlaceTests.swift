import XCTest
@testable import Wait

/// Places picked from search: how they read, open in Maps, and are kept.
final class PlaceTests: XCTestCase {
    private let harbor = Place(name: "Blue Harbor", address: "123 Main St, Riverton",
                                 latitude: 30.2672, longitude: -87.7431)

    func testHowAPlaceReads() {
        XCTAssertEqual(harbor.label, "Blue Harbor, 123 Main St, Riverton")
        // An address search: the name is the street, so it's not said twice.
        let home = Place(name: "123 Main St", address: "123 Main St, Riverton", latitude: 0, longitude: 0)
        XCTAssertEqual(home.label, "123 Main St, Riverton")
        XCTAssertEqual(Place(name: "Riverside Park", address: "", latitude: 0, longitude: 0).label, "Riverside Park")
    }

    func testAddressFromSearchBits() {
        XCTAssertEqual(Place.address(number: "123", street: "Main St", city: "Riverton"), "123 Main St, Riverton")
        XCTAssertEqual(Place.address(number: nil, street: "Main St", city: nil), "Main St")
        XCTAssertEqual(Place.address(number: nil, street: nil, city: "Riverton"), "Riverton")
        XCTAssertEqual(Place.address(number: " ", street: nil, city: ""), "")
    }

    func testMapsOpensRightOnIt() throws {
        let url = try XCTUnwrap(harbor.mapsURL)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "q" }?.value, "Blue Harbor")
        XCTAssertEqual(items.first { $0.name == "ll" }?.value, "30.267200,-87.743100")

        let links = DetailLinks.find(location: harbor.label, note: nil, place: harbor)
        XCTAssertEqual(links.map(\.url), [url])
        XCTAssertEqual(links.first?.text, "Blue Harbor, 123 Main St, Riverton")
    }

    func testPlacesAreSavedWithItemsAndListEntries() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        var dinner = Item(title: "Dinner")
        dinner.location = harbor.label
        dinner.place = harbor
        store.add(dinner)
        XCTAssertEqual(store.items.first?.place, harbor)

        let list = store.createList(name: "Restaurants to try", kind: .places)
        var entry = try XCTUnwrap(store.addEntry("Blue Harbor", to: list))
        entry.place = harbor
        store.update(entry)
        XCTAssertEqual(store.entries.first { $0.id == entry.id }?.place, harbor)
    }

    func testTheChatMovingItSomewhereElseForgetsTheOldSpot() {
        var dinner = Item(title: "Dinner")
        dinner.location = harbor.label
        dinner.place = harbor
        var moved = CaptureMapper.captured(from: dinner, calendar: TestClock.calendar)
        moved.location = "Casa Mono"
        let change = CaptureMapper.change(CaptureAction(type: .update, ref: "i1", item: moved), to: dinner,
                                          now: TestClock.now, calendar: TestClock.calendar)
        XCTAssertEqual(change?.after.location, "Casa Mono")
        XCTAssertNil(change?.after.place)
    }

    func testSearchIsTheStandardLevel() {
        XCTAssertEqual(LocationLevel(rawValue: "nope") ?? .search, .search)
        XCTAssertEqual(LocationLevel.allCases.map(\.title), ["Off", "Search places", "My places"])
    }
}

extension PlaceTests {
    func testGoogleMapsFindsTheSamePlace() throws {
        let url = try XCTUnwrap(harbor.googleMapsURL)
        XCTAssertEqual(url.host, "www.google.com")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "api" }?.value, "1")
        XCTAssertEqual(items.first { $0.name == "query" }?.value, "Blue Harbor, 123 Main St, Riverton")
        // No address: the exact spot.
        let pin = Place(name: "Picnic spot", address: "", latitude: 30.25, longitude: -87.75)
        let pinQuery = URLComponents(url: try XCTUnwrap(pin.googleMapsURL), resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "query" }?.value
        XCTAssertEqual(pinQuery, "30.250000,-87.750000")
        // Typed text gets both too.
        let typed = DetailLinks.find(location: "Casa Mono", note: nil)
        XCTAssertEqual(typed.first?.googleURL?.host, "www.google.com")
        XCTAssertNil(DetailLinks.find(location: nil, note: "Call 917-555-0188").first?.googleURL)
    }

    func testHabitsKeepTheirPlace() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let gym = try XCTUnwrap(store.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3, place: harbor))
        XCTAssertEqual(store.habits.first { $0.id == gym.id }?.place, harbor)
        var moved = gym
        moved.place = nil
        store.update(moved)
        XCTAssertNil(store.habits.first { $0.id == gym.id }?.place)
    }
}

/// How far a search result is, in miles or kilometers.
final class DistanceTests: XCTestCase {
    func testMilesAndKilometers() {
        XCTAssertEqual(Distance.text(meters: 1287, miles: true), "0.8 mi")
        XCTAssertEqual(Distance.text(meters: 30_000, miles: true), "19 mi")
        XCTAssertEqual(Distance.text(meters: 432, miles: false), "430 m")
        XCTAssertEqual(Distance.text(meters: 4_100, miles: false), "4.1 km")
    }
}
