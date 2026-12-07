import XCTest
@testable import Wait

/// Pasted Apple Maps and Google Maps links.
final class MapLinksTests: XCTestCase {
    private func parse(_ text: String) -> MapLinks.Found? {
        URL(string: text).flatMap(MapLinks.parse)
    }

    func testGooglePlaceLinkUsesThePlaceNotTheView() {
        let found = parse("https://www.google.com/maps/place/Los+Mariscos/@30.2600,-97.7400,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d30.2672!4d-97.7431!16s%2Fg%2F11")
        XCTAssertEqual(found?.name, "Los Mariscos")
        XCTAssertEqual(found?.latitude, 30.2672)
        XCTAssertEqual(found?.longitude, -97.7431)
    }

    func testGoogleViewAndSearchLinks() {
        let view = parse("https://www.google.com/maps/@30.25,-97.75,15z")
        XCTAssertEqual(view?.latitude, 30.25)
        XCTAssertEqual(view?.longitude, -97.75)

        let search = parse("https://www.google.com/maps/search/?api=1&query=Casa+Mono+NYC")
        XCTAssertEqual(search?.query, "Casa Mono NYC")
        XCTAssertFalse(search?.hasSpot ?? true)

        let pin = parse("https://maps.google.com/?q=30.1,-97.2")
        XCTAssertEqual(pin?.latitude, 30.1)
    }

    func testAppleMapsLinks() {
        let shared = parse("https://maps.apple.com/?ll=30.2672,-97.7431&q=Los%20Mariscos")
        XCTAssertEqual(shared?.name, "Los Mariscos")
        XCTAssertEqual(shared?.latitude, 30.2672)

        let newer = parse("https://maps.apple.com/place?coordinate=30.5,-97.5&name=Zilker%20Park")
        XCTAssertEqual(newer?.name, "Zilker Park")
        XCTAssertEqual(newer?.longitude, -97.5)

        let address = parse("https://maps.apple.com/?address=123%20Main%20St,%20Austin")
        XCTAssertEqual(address?.query, "123 Main St, Austin")
    }

    func testFindsTheLinkInSharedTextAndKnowsShortLinks() throws {
        let text = "Los Mariscos\nhttps://maps.app.goo.gl/AbC123xyz"
        let url = try XCTUnwrap(MapLinks.url(in: text))
        XCTAssertTrue(MapLinks.needsOpening(url))
        XCTAssertNil(MapLinks.url(in: "see you at https://example.com"))
        XCTAssertNil(MapLinks.url(in: "tacos on 5th"))
        XCTAssertNil(parse("https://example.com/maps/place/Nope"))
    }

    func testCoordinates() {
        XCTAssertNotNil(MapLinks.coordinates("30.2672, -97.7431"))
        XCTAssertNil(MapLinks.coordinates("95,10"))  // not on Earth
        XCTAssertNil(MapLinks.coordinates("Main St, Austin"))
    }
}
