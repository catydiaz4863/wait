import XCTest
@testable import Wait

/// "Heads up" lines. Now = Wed Dec 9 2026, 10:00 New York; my day is 9:00 – 21:30.
final class RealityCheckTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now
    private let hours = Slotting.day

    private func at(_ title: String, _ hour: Int, _ minute: Int = 0, day: Int = 9, until: (Int, Int)? = nil,
                    kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, hour, minute)
        item.endAt = until.map { TestClock.date(2026, 12, day, $0.0, $0.1) }
        return item
    }

    private func notes(_ changed: [Item], among others: [Item], moves: [String: Int] = [:]) -> [RealityCheck.Note] {
        RealityCheck.notes(for: changed, among: others + changed, moves: moves, hours: hours, now: now, calendar: calendar)
    }

    // MARK: Overlaps

    func testOverlapWithAPlan() {
        let dentist = at("Dentist", 15, until: (16, 0))
        let coffee = at("Coffee", 15, 30)
        let result = notes([coffee], among: [dentist])
        XCTAssertEqual(result.map(\.kind), [.overlap])
        XCTAssertTrue(result[0].text.hasPrefix("\u{201C}Coffee\u{201D} overlaps \u{201C}Dentist\u{201D} ("), result[0].text)
    }

    func testClashMovesInOneTap() {
        let dentist = at("Dentist", 15, until: (16, 0))
        let coffee = at("Coffee", 15, 30, until: (16, 0))
        let result = notes([coffee], among: [dentist])
        XCTAssertEqual(result.first?.moveId, coffee.id)  // the one I just added moves
        XCTAssertEqual(result.first?.clashWith?.hasPrefix("\u{201C}Dentist\u{201D} ("), true)
        let times = RealityCheck.freeTimes(for: coffee, among: [dentist, coffee], hours: hours,
                                           now: now, calendar: calendar)
        XCTAssertFalse(times.isEmpty)
        for start in times {
            let moved = RealityCheck.moved(coffee, to: start, calendar: calendar)
            XCTAssertEqual(moved.endAt?.timeIntervalSince(start), 30 * 60)  // same length
            XCTAssertTrue(notes([moved], among: [dentist]).isEmpty, "\(start)")  // no clash anymore
        }
        XCTAssertTrue(RealityCheck.freeTimes(for: Item(title: "No time"), among: [dentist], hours: hours,
                                             now: now, calendar: calendar).isEmpty)
    }

    func testBackToBackAndToDosAloneAreFine() {
        let dentist = at("Dentist", 15, until: (16, 0))
        XCTAssertTrue(notes([at("Coffee", 16)], among: [dentist]).isEmpty)  // starts as it ends
        let dishes = at("Dishes", 20, kind: .task)
        XCTAssertTrue(notes([at("Laundry", 20, kind: .task)], among: [dishes]).isEmpty)  // two to-dos: flexible
    }

    func testFinishedThingsDontCount() {
        var dentist = at("Dentist", 15)
        dentist.status = .done
        XCTAssertTrue(notes([at("Coffee", 15)], among: [dentist]).isEmpty)
        var dropped = at("Coffee", 15)
        dropped.status = .dropped
        XCTAssertTrue(notes([dropped], among: [at("Dentist", 15)]).isEmpty)
    }

    // MARK: Trips

    func testDuringATrip() {
        var miami = Item.on(12, "Miami", precision: .range)
        miami.kind = .plan
        miami.endAt = TestClock.day(14)
        let brunch = Item.on(13, "Brunch")
        let result = notes([brunch], among: [miami])
        XCTAssertEqual(result.map(\.kind), [.duringTrip])
        XCTAssertTrue(result[0].text.hasPrefix("\u{201C}Brunch\u{201D} is during \u{201C}Miami\u{201D} ("), result[0].text)
        XCTAssertTrue(notes([Item.on(15, "After")], among: [miami]).isEmpty)
    }

    // MARK: Packed days

    func testPackedByCount() {
        let saturday = (1...5).map { Item.on(12, "Thing \($0)") }
        let result = notes([Item.on(12, "One more")], among: saturday)
        XCTAssertEqual(result.map(\.text), ["Saturday already has 6 things on it."])
        XCTAssertTrue(notes([Item.on(12, "One more")], among: Array(saturday.prefix(4))).isEmpty)
    }

    func testPackedByHours() {
        let workshop = at("Workshop", 9, day: 10, until: (19, 0))  // 10 h
        let result = notes([at("Dinner", 20, day: 10)], among: [workshop])
        XCTAssertEqual(result.map(\.text), ["Tomorrow is packed: about 11 h booked."])
    }

    // MARK: Moves, order and limit

    func testKeepsMoving() {
        let dentist = Item.on(14, "Dentist")
        XCTAssertEqual(notes([dentist], among: [], moves: [dentist.id: 3]).map(\.text),
                       ["You've moved \u{201C}Dentist\u{201D} 3 times now."])
        XCTAssertTrue(notes([dentist], among: [], moves: [dentist.id: 2]).isEmpty)
    }

    func testMostUsefulFirstAndAtMostTwo() {
        var miami = Item.on(9, "Staycation", precision: .range)
        miami.kind = .plan
        miami.endAt = TestClock.day(11)
        let packed = (1...5).map { Item.on(9, "Thing \($0)") }
        let coffee = at("Coffee", 15)
        let result = notes([coffee], among: [miami, at("Dentist", 15)] + packed, moves: [coffee.id: 4])
        XCTAssertEqual(result.map(\.kind), [.overlap, .duringTrip])
    }

    func testDayNames() {
        XCTAssertEqual(RealityCheck.dayName(TestClock.day(9), now: now, calendar: calendar), "Today")
        XCTAssertEqual(RealityCheck.dayName(TestClock.day(10), now: now, calendar: calendar), "Tomorrow")
        XCTAssertEqual(RealityCheck.dayName(TestClock.day(12), now: now, calendar: calendar), "Saturday")
        XCTAssertEqual(RealityCheck.dayName(TestClock.day(20), now: now, calendar: calendar), "Dec 20")
    }

    // MARK: In the chat

    func testCaptureGetsHeadsUp() throws {
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        store.add(at("Dentist", 15, until: (16, 0)))
        let result = CaptureResult(created: [at("Coffee", 15, 30)], changes: [], summary: "Added coffee.", question: nil)
        store.applyCapture(result)
        XCTAssertEqual(store.realityCheck(result, now: now, calendar: calendar).map(\.kind), [.overlap])

        let nothing = CaptureResult(created: [], changes: [], summary: nil, question: nil)
        XCTAssertTrue(store.realityCheck(nothing, now: now, calendar: calendar).isEmpty)
    }
}
