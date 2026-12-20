import XCTest
@testable import Wait

/// 46: easy sentences added on the phone when AI chat is off.
final class SimpleAddTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now  // Wed Dec 9, 10:00

    private func add(_ text: String) -> Item? {
        SimpleAdd.item(from: text, now: now, calendar: calendar)
    }

    func testAThingWithATimeIsAPlan() throws {
        let item = try XCTUnwrap(add("dentist tomorrow at 3pm"))
        XCTAssertEqual(item.title, "Dentist")
        XCTAssertEqual(item.kind, .plan)
        XCTAssertEqual(item.timePrecision, .exact)
        XCTAssertEqual(item.startAt, TestClock.date(2026, 12, 10, 15))
    }

    func testAThingWithADayIsAToDo() throws {
        let item = try XCTUnwrap(add("call mom tomorrow"))
        XCTAssertEqual(item.title, "Call mom")
        XCTAssertEqual(item.kind, .task)
        XCTAssertEqual(item.timePrecision, .day)
        XCTAssertEqual(item.startAt, TestClock.date(2026, 12, 10))
    }

    func testRemindMeStaysAToDo() throws {
        let item = try XCTUnwrap(add("remind me to take out the trash tonight"))
        XCTAssertEqual(item.title, "Take out the trash")
        XCTAssertEqual(item.kind, .task)
        XCTAssertEqual(item.partOfDay, .evening)
        XCTAssertEqual(item.importance, .must)
    }

    func testHarderOnesOpenTheForm() {
        XCTAssertNil(add("lunch with angel sometime next week, maybe thai"))
        XCTAssertNil(add("gym every monday at 7am"))
        XCTAssertNil(add("dentist tomorrow at 3 and pick up meds"))
        XCTAssertNil(add("am I free tomorrow at 3?"))
        XCTAssertNil(add("pay Priya back $40 tomorrow"))
        // No day or time: nothing to go on.
        XCTAssertNil(add("buy clothes"))
        // Only a time, no thing.
        XCTAssertNil(add("tomorrow at 3"))
    }

    func testListEntries() {
        XCTAssertEqual(SimpleAdd.listEntries(from: "eggs, milk and bread"), ["Eggs", "Milk", "Bread"])
        XCTAssertEqual(SimpleAdd.listEntries(from: "oat milk"), ["Oat milk"])
        XCTAssertNil(SimpleAdd.listEntries(from: "do we still need eggs?"))
        XCTAssertNil(SimpleAdd.listEntries(from: "remember to grab the big bag of dog food from the back"))
    }
}
