import XCTest
@testable import Wait

/// Map links pasted into the chat land on what it makes.
final class CaptureLinksTests: XCTestCase {
    private let harbor = Place(name: "Blue Harbor", address: "123 Main St, Riverton", latitude: 30.26, longitude: -87.74)
    private let gym = Place(name: "Summit Gym", address: "1 Oak St, Riverton", latitude: 30.3, longitude: -87.7)

    private func result(created: [Item] = [], listChanges: [ListChange] = []) -> CaptureResult {
        CaptureResult(created: created, changes: [], summary: nil, question: nil, listChanges: listChanges)
    }

    func testFindsEveryLinkInAMessage() {
        let text = "dinner here https://maps.app.goo.gl/abc then gym https://maps.apple.com/?ll=1,2&q=Gym ok"
        XCTAssertEqual(MapLinks.links(in: text).count, 2)
        XCTAssertTrue(MapLinks.links(in: "dinner friday at 8").isEmpty)
    }

    func testThePlanGetsTheExactPlace() {
        var dinner = Item(title: "Dinner at Blue Harbor")
        dinner.location = "Blue Harbor"
        var outcome = result(created: [dinner])
        CaptureMapper.attach([harbor], to: &outcome)
        XCTAssertEqual(outcome.created.first?.place, harbor)
        XCTAssertEqual(outcome.created.first?.location, "Blue Harbor, 123 Main St, Riverton")
    }

    func testOneLinkAndOneNewThingGoTogether() {
        var outcome = result(created: [Item(title: "Dinner friday")])  // "dinner here friday"
        CaptureMapper.attach([harbor], to: &outcome)
        XCTAssertEqual(outcome.created.first?.place, harbor)
    }

    func testTwoLinksGoToTheRightThings() {
        var dinner = Item(title: "Dinner")
        dinner.location = "Blue Harbor"
        let workout = Item(title: "Workout at Summit Gym")
        var outcome = result(created: [dinner, workout])
        CaptureMapper.attach([harbor, gym], to: &outcome)
        XCTAssertEqual(outcome.created.map(\.place), [harbor, gym])
    }

    func testARestaurantForTheListGetsItsAddress() {
        let list = ItemList(name: "Restaurants to try", kind: .places)
        let entry = ListEntry(listId: list.id, text: "Blue Harbor")
        var outcome = result(listChanges: [ListChange(kind: .added, list: list, before: nil, after: entry)])
        CaptureMapper.attach([harbor], to: &outcome)
        XCTAssertEqual(outcome.listChanges.first?.after.place, harbor)
    }

    func testNoLinksChangesNothing() {
        var outcome = result(created: [Item(title: "Dinner")])
        CaptureMapper.attach([], to: &outcome)
        XCTAssertNil(outcome.created.first?.place)
    }
}
