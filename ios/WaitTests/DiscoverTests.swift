import CoreLocation
import XCTest
@testable import Wait

final class DiscoverTests: XCTestCase {
    private let here = CLLocation(latitude: 30.2672, longitude: -87.7431)

    private func place(_ name: String, north km: Double, kind: String = "restaurant") -> Place {
        Place(name: name, address: "Main St", latitude: 30.2672 + km / 111, longitude: -87.7431, category: kind)
    }

    func testNewPlacesNearestFirstWithoutOnesOnMyLists() {
        var marlowes = ListEntry(listId: "l", text: "Marlowe's")
        marlowes.place = place("Renée's Café", north: 1)
        let ramen = ListEntry(listId: "l", text: "Ramen Kiko")
        let found = Discover.pick([
            place("Far Fish", north: 5),
            place("Renée's Café", north: 1),  // on my list (same spot)
            place("Ramen Kiko", north: 2),  // on my list (by name)
            place("Near Fish", north: 0.5),
            place("Near Fish", north: 0.5),   // twice from Maps
            place("Another City Oyster", north: 80),  // too far
        ], around: here, known: [marlowes, ramen])

        XCTAssertEqual(found.map(\.place.name), ["Near Fish", "Far Fish"])
        XCTAssertEqual(found.first?.meters ?? 0, 500, accuracy: 30)
    }

    func testNamesCompareLoosely() {
        XCTAssertEqual(Discover.normalized("Renée's  Café!"), "marlowes cafe")
        XCTAssertTrue(Discover.isKnown(place("Blue Harbor Seafood", north: 3),
                                       known: [ListEntry(listId: "l", text: "Blue Harbor")]))
        XCTAssertFalse(Discover.isKnown(place("Bar", north: 3), known: [ListEntry(listId: "l", text: "Ba")]))
    }

    func testSavesToMyToTryList() {
        let favorites = ItemList(name: "Favorites", kind: .places)
        let toTry = ItemList(name: "Restaurants to try", kind: .places)
        let groceries = ItemList(name: "Groceries", kind: .shopping)
        let spot = place("Near Fish", north: 1)
        XCTAssertEqual(Discover.saveList(for: spot, lists: [groceries, favorites, toTry])?.id, toTry.id)
        XCTAssertEqual(Discover.saveList(for: spot, lists: [groceries, favorites])?.id, favorites.id)
        XCTAssertNil(Discover.saveList(for: spot, lists: [groceries]))
        XCTAssertEqual(Discover.newListName(for: spot), "Restaurants to try")
        XCTAssertEqual(Discover.newListName(for: place("Riverside", north: 1, kind: "park")), "Places to go")
    }

    func testIdeasFitTheHourAndWhatILove() {
        let memories = [
            Memory(text: "Loves seafood", category: .likes),
            Memory(text: "Loves the chilaquiles at Marlowe's", category: .likes),  // too specific
            Memory(text: "Maya is their sister", category: .people),
        ]
        let morning = Discover.ideas(memories: memories, now: TestClock.date(2026, 12, 9, 9), calendar: TestClock.calendar)
        XCTAssertEqual(morning, ["Seafood", "Brunch", "Coffee", "Bakery"])
        let late = Discover.ideas(memories: [], now: TestClock.date(2026, 12, 9, 23), calendar: TestClock.calendar)
        XCTAssertEqual(late.first, "Bar")
    }

    func testChatSearchGoesWithTheNewPlan() {
        let plan = CaptureService.Plan(
            actions: [CaptureAction(type: .create, item: CapturedItem(
                title: "Dinner with Sam", kind: "plan", importance: "nice", firmness: "flexible",
                precision: "partOfDay", date: "2026-12-11", time: "", endDate: "", endTime: "",
                partOfDay: "evening", waitingOn: "", note: ""))],
            summary: "", question: "",
            discover: CaptureService.DiscoverWire(query: "seafood restaurant", action: 0, reason: "you love seafood"))
        let result = CaptureMapper.result(of: plan, context: [:], now: TestClock.now, calendar: TestClock.calendar)
        XCTAssertEqual(result.discover?.query, "seafood restaurant")
        XCTAssertEqual(result.discover?.reason, "you love seafood")
        XCTAssertEqual(result.discover?.itemId, result.created.first?.id)

        let none = CaptureMapper.result(
            of: CaptureService.Plan(actions: [], summary: "", question: "",
                                    discover: CaptureService.DiscoverWire(query: "  ")),
            context: [:], now: TestClock.now, calendar: TestClock.calendar)
        XCTAssertNil(none.discover)
    }

    func testDecodesDiscover() throws {
        let wire = try JSONDecoder().decode(CaptureService.DiscoverWire.self, from: Data(#"{"query":"bakery"}"#.utf8))
        XCTAssertEqual(wire, CaptureService.DiscoverWire(query: "bakery", action: -1, reason: ""))
    }
}
