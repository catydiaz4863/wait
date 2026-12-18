import XCTest
@testable import Wait

/// "✅ Log it when I'm here" on a habit (35.6).
final class HabitPlaceTests: XCTestCase {
    private let yoga = Place(name: "Core Yoga", address: "1100 S Lamar", latitude: 30.25, longitude: -97.76)
    private let gym = Place(name: "Gym", address: "", latitude: 30.30, longitude: -97.70)

    func testTurningItOnSavesThePlace() {
        let places = MyPlaces.logging(habitId: "h1", emoji: "🧘", at: yoga, on: true, stayMinutes: 45, in: [])
        XCTAssertEqual(places.count, 1)
        XCTAssertEqual(places.first?.name, "Core Yoga")
        XCTAssertEqual(places.first?.habitId, "h1")
        XCTAssertEqual(places.first?.mode, .auto)
        XCTAssertEqual(places.first?.habitStay, 45 * 60)
    }

    func testAPlaceIAlreadyTaggedThereIsUsed() {
        let mine = MyPlace(name: "Yoga", emoji: "🧘", place: yoga)
        let places = MyPlaces.logging(habitId: "h1", emoji: "🧘", at: yoga, on: true, stayMinutes: 10, in: [mine])
        XCTAssertEqual(places.map(\.id), [mine.id])
        XCTAssertEqual(places.first?.habitId, "h1")
        XCTAssertEqual(places.first?.stayMinutes, 10)
    }

    func testTurningItOffForgetsAPlaceThatWasOnlyForIt() {
        let on = MyPlaces.logging(habitId: "h1", emoji: "🧘", at: yoga, on: true, stayMinutes: 20, in: [])
        XCTAssertEqual(MyPlaces.logging(habitId: "h1", emoji: "🧘", at: yoga, on: false, stayMinutes: 20, in: on), [])
        // A store that also reminds me of my list stays, without the habit.
        var shop = on[0]
        shop.store = "H-E-B"
        let kept = MyPlaces.logging(habitId: "h1", emoji: "🧘", at: yoga, on: false, stayMinutes: 20, in: [shop])
        XCTAssertEqual(kept.count, 1)
        XCTAssertNil(kept.first?.habitId)
    }

    func testMovingTheHabitMovesItsPlace() {
        let on = MyPlaces.logging(habitId: "h1", emoji: "🏋️", at: yoga, on: true, stayMinutes: 20, in: [])
        let moved = MyPlaces.logging(habitId: "h1", emoji: "🏋️", at: gym, on: true, stayMinutes: 20, in: on)
        XCTAssertEqual(moved.map(\.name), ["Gym"])
    }

    func testTheStayItNeedsIsTheOneIPicked() {
        let habit = Habit(id: "h1", name: "Yoga class")
        var place = MyPlace(name: "Core Yoga", emoji: "🧘", place: yoga, habitId: "h1", mode: .auto, stayMinutes: 10)
        XCTAssertNotNil(Visits.autoLog(at: place, stayed: 11 * 60, habits: [habit], loggedToday: []))
        place.stayMinutes = 45
        XCTAssertNil(Visits.autoLog(at: place, stayed: 30 * 60, habits: [habit], loggedToday: []))
        place.stayMinutes = nil
        XCTAssertNotNil(Visits.autoLog(at: place, stayed: 20 * 60, habits: [habit], loggedToday: []))
    }
}
