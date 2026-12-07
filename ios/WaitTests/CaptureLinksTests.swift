import XCTest
@testable import Wait

/// Map links pasted into the chat land on what it makes.
final class CaptureLinksTests: XCTestCase {
    private let mariscos = Place(name: "Los Mariscos", address: "123 Main St, Austin", latitude: 30.26, longitude: -97.74)
    private let gym = Place(name: "Gold's Gym", address: "1 Oak St, Austin", latitude: 30.3, longitude: -97.7)

    private func result(created: [Item] = [], listChanges: [ListChange] = []) -> CaptureResult {
        CaptureResult(created: created, changes: [], summary: nil, question: nil, listChanges: listChanges)
    }

    func testFindsEveryLinkInAMessage() {
        let text = "dinner here https://maps.app.goo.gl/abc then gym https://maps.apple.com/?ll=1,2&q=Gym ok"
        XCTAssertEqual(MapLinks.links(in: text).count, 2)
        XCTAssertTrue(MapLinks.links(in: "dinner friday at 8").isEmpty)
    }

    func testThePlanGetsTheExactPlace() {
        var dinner = Item(title: "Dinner at Los Mariscos")
        dinner.location = "Los Mariscos"
        var outcome = result(created: [dinner])
        CaptureMapper.attach([mariscos], to: &outcome)
        XCTAssertEqual(outcome.created.first?.place, mariscos)
        XCTAssertEqual(outcome.created.first?.location, "Los Mariscos, 123 Main St, Austin")
    }

    func testOneLinkAndOneNewThingGoTogether() {
        var outcome = result(created: [Item(title: "Dinner friday")])  // "dinner here friday"
        CaptureMapper.attach([mariscos], to: &outcome)
        XCTAssertEqual(outcome.created.first?.place, mariscos)
    }

    func testTwoLinksGoToTheRightThings() {
        var dinner = Item(title: "Dinner")
        dinner.location = "Los Mariscos"
        let workout = Item(title: "Workout at Gold's Gym")
        var outcome = result(created: [dinner, workout])
        CaptureMapper.attach([mariscos, gym], to: &outcome)
        XCTAssertEqual(outcome.created.map(\.place), [mariscos, gym])
    }

    func testARestaurantForTheListGetsItsAddress() {
        let list = ItemList(name: "Restaurants to try", kind: .places)
        let entry = ListEntry(listId: list.id, text: "Los Mariscos")
        var outcome = result(listChanges: [ListChange(kind: .added, list: list, before: nil, after: entry)])
        CaptureMapper.attach([mariscos], to: &outcome)
        XCTAssertEqual(outcome.listChanges.first?.after.place, mariscos)
    }

    func testNoLinksChangesNothing() {
        var outcome = result(created: [Item(title: "Dinner")])
        CaptureMapper.attach([], to: &outcome)
        XCTAssertNil(outcome.created.first?.place)
    }
}
