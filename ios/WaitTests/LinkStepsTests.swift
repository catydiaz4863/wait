import XCTest
@testable import Wait

/// Linked, part 5: steps across days.
final class LinkStepsTests: XCTestCase {
    func testBreakItIntoStepsAsksTheChat() {
        XCTAssertEqual(Links.stepsAsk(for: Item(title: "Move to the new place")), "Break Move to the new place into steps")
    }
}
