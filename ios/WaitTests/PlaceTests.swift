import XCTest
@testable import Wait

/// Places picked from search: how they read, open in Maps, and are kept.
final class PlaceTests: XCTestCase {
    private let mariscos = Place(name: "Los Mariscos", address: "123 Main St, Austin",
                                 latitude: 30.2672, longitude: -97.7431)

    func testHowAPlaceReads() {
        XCTAssertEqual(mariscos.label, "Los Mariscos, 123 Main St, Austin")
        // An address search: the name is the street, so it's not said twice.
        let home = Place(name: "123 Main St", address: "123 Main St, Austin", latitude: 0, longitude: 0)
        XCTAssertEqual(home.label, "123 Main St, Austin")
        XCTAssertEqual(Place(name: "Zilker Park", address: "", latitude: 0, longitude: 0).label, "Zilker Park")
    }

    func testAddressFromSearchBits() {
        XCTAssertEqual(Place.address(number: "123", street: "Main St", city: "Austin"), "123 Main St, Austin")
        XCTAssertEqual(Place.address(number: nil, street: "Main St", city: nil), "Main St")
        XCTAssertEqual(Place.address(number: nil, street: nil, city: "Austin"), "Austin")
        XCTAssertEqual(Place.address(number: " ", street: nil, city: ""), "")
    }

    func testMapsOpensRightOnIt() throws {
        let url = try XCTUnwrap(mariscos.mapsURL)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "q" }?.value, "Los Mariscos")
        XCTAssertEqual(items.first { $0.name == "ll" }?.value, "30.267200,-97.743100")

        let links = DetailLinks.find(location: mariscos.label, note: nil, place: mariscos)
        XCTAssertEqual(links.map(\.url), [url])
        XCTAssertEqual(links.first?.text, "Los Mariscos, 123 Main St, Austin")
    }

    func testPlacesAreSavedWithItemsAndListEntries() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        var dinner = Item(title: "Dinner")
        dinner.location = mariscos.label
        dinner.place = mariscos
        store.add(dinner)
        XCTAssertEqual(store.items.first?.place, mariscos)

        let list = store.createList(name: "Restaurants to try", kind: .places)
        var entry = try XCTUnwrap(store.addEntry("Los Mariscos", to: list))
        entry.place = mariscos
        store.update(entry)
        XCTAssertEqual(store.entries.first { $0.id == entry.id }?.place, mariscos)
    }

    func testTheChatMovingItSomewhereElseForgetsTheOldSpot() {
        var dinner = Item(title: "Dinner")
        dinner.location = mariscos.label
        dinner.place = mariscos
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
        let url = try XCTUnwrap(mariscos.googleMapsURL)
        XCTAssertEqual(url.host, "www.google.com")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "api" }?.value, "1")
        XCTAssertEqual(items.first { $0.name == "query" }?.value, "Los Mariscos, 123 Main St, Austin")
        // No address: the exact spot.
        let pin = Place(name: "Picnic spot", address: "", latitude: 30.25, longitude: -97.75)
        let pinQuery = URLComponents(url: try XCTUnwrap(pin.googleMapsURL), resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "query" }?.value
        XCTAssertEqual(pinQuery, "30.250000,-97.750000")
        // Typed text gets both too.
        let typed = DetailLinks.find(location: "Casa Mono", note: nil)
        XCTAssertEqual(typed.first?.googleURL?.host, "www.google.com")
        XCTAssertNil(DetailLinks.find(location: nil, note: "Call 917-555-0188").first?.googleURL)
    }

    func testHabitsKeepTheirPlace() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let gym = try XCTUnwrap(store.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3, place: mariscos))
        XCTAssertEqual(store.habits.first { $0.id == gym.id }?.place, mariscos)
        var moved = gym
        moved.place = nil
        store.update(moved)
        XCTAssertNil(store.habits.first { $0.id == gym.id }?.place)
    }
}
