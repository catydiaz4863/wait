import XCTest
@testable import Wait

/// C9: asking the chat about a private thing says why it can't see it.
final class PrivateMentionTests: XCTestCase {
    private func item(_ title: String, private isPrivate: Bool) -> Item {
        var item = Item(title: title)
        item.keepPrivate = isPrivate ? true : nil
        return item
    }

    func testNamesThePrivateThing() {
        let items = [item("Therapy with Dr. Lee", private: true), item("Gym", private: false)]
        let note = PrivateMention.note("when is my therapy this week?", items: items)
        XCTAssertNotNil(note)
        XCTAssertTrue(note!.contains("“Therapy with Dr. Lee” is private"))
    }

    func testNothingForOrdinaryThingsOrShortWords() {
        let items = [item("Gym", private: true), item("Dentist", private: false)]
        XCTAssertNil(PrivateMention.note("when is the dentist?", items: items))
        XCTAssertNil(PrivateMention.note("gym later?", items: items))  // "gym" is too short to be sure
    }
}
