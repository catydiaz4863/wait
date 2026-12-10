import XCTest
@testable import Wait

/// Features finding you: one offer a day, never again once answered, and the "hold to
/// talk" hint that stops once it's learned.
final class OffersTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }
    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }
    private func fresh() -> UserDefaults {
        UserDefaults(suiteName: "OffersTests.\(UUID())")!
    }
    private let heb = Place(name: "HEB", address: "1 Main St", latitude: 30.26, longitude: -97.74)

    func testOneOfferADayAndNeverAgainOnceAnswered() {
        let defaults = fresh()
        let today = date(10, 9), tomorrow = date(11, 9)
        XCTAssertTrue(Offers.available("tag-heb", now: today, calendar: calendar, defaults: defaults))
        Offers.noteShown("tag-heb", now: today, calendar: calendar, defaults: defaults)
        XCTAssertTrue(Offers.available("tag-heb", now: today, calendar: calendar, defaults: defaults))
        XCTAssertFalse(Offers.available("tag-gym", now: today, calendar: calendar, defaults: defaults))
        XCTAssertTrue(Offers.available("tag-gym", now: tomorrow, calendar: calendar, defaults: defaults))

        Offers.answer("tag-heb", defaults: defaults)
        XCTAssertFalse(Offers.available("tag-heb", now: tomorrow, calendar: calendar, defaults: defaults))
        XCTAssertTrue(Offers.answered("tag-heb", defaults: defaults))
    }

    func testAPlanAtAnUntaggedPlaceIsOfferedUntilItsTagged() {
        var plan = Item(title: "Pick up curbside")
        plan.place = heb
        plan.location = "HEB"
        plan.startAt = date(10, 17)
        let now = date(10, 9)

        let offers = PlaceOffer.candidates(habits: [], lists: [], items: [plan], places: [],
                                           now: now, calendar: calendar)
        XCTAssertEqual(offers.map(\.name), ["HEB"])
        XCTAssertEqual(offers.first?.suggestion?.place, heb)

        let tagged = MyPlace(name: "HEB", emoji: "🛒", place: heb)
        XCTAssertTrue(PlaceOffer.candidates(habits: [], lists: [], items: [plan], places: [tagged],
                                            now: now, calendar: calendar).isEmpty)
        XCTAssertTrue(PlaceOffer.forItems([plan], places: [tagged]).isEmpty)
        XCTAssertEqual(PlaceOffer.forItems([plan, plan], places: []).count, 1)
    }

    func testFindsATagNearbyOrByName() {
        let tagged = MyPlace(name: "HEB", emoji: "🛒", place: heb)
        let nextDoor = Place(name: "HEB curbside", address: "", latitude: 30.2605, longitude: -97.74)
        XCTAssertNotNil(MyPlaces.tagged(near: nextDoor, named: "curbside", in: [tagged]))
        XCTAssertNotNil(MyPlaces.tagged(near: nil, named: "HEB", in: [tagged]))
        let farAway = Place(name: "Target", address: "", latitude: 30.4, longitude: -97.9)
        XCTAssertNil(MyPlaces.tagged(near: farAway, named: "Target", in: [tagged]))
    }

    func testHoldHintOnceADayUntilItsLearned() {
        let defaults = fresh()
        let today = date(10, 9)
        XCTAssertTrue(HoldHint.canShow(now: today, calendar: calendar, defaults))
        HoldHint.noteShown(now: today, calendar: calendar, defaults)
        XCTAssertFalse(HoldHint.canShow(now: today, calendar: calendar, defaults))
        XCTAssertTrue(HoldHint.canShow(now: date(11, 9), calendar: calendar, defaults))

        for _ in 0..<HoldHint.learnedAfter { HoldHint.noteUsed(defaults) }
        XCTAssertFalse(HoldHint.canShow(now: date(12, 9), calendar: calendar, defaults))
    }

    func testHoldHintSpeaksToTheTimeOfDay() {
        XCTAssertEqual(HoldHint.text(now: date(10, 8), calendar: calendar), "Hold to plan your day")
        XCTAssertEqual(HoldHint.text(now: date(10, 2), calendar: calendar), "Hold to talk about today")
    }
}
