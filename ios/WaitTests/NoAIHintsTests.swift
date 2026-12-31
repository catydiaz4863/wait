import XCTest
@testable import Wait

/// C8: with AI off, the form names what the phone couldn't work out.
final class NoAIHintsTests: XCTestCase {
    func testRepeatAndException() {
        XCTAssertEqual(NoAIHints.unread("Book club every other Tuesday except holidays"),
                       ["every other Tuesday", "except holidays"])
    }

    func testWholeWordsOnly() {
        XCTAssertEqual(NoAIHints.unread("Beach day with everyone Saturday"), [])
    }

    func testSpanish() {
        XCTAssertEqual(NoAIHints.unread("Gym cada lunes, excepto feriados"), ["cada lunes", "excepto feriados"])
    }

    func testSentence() {
        XCTAssertNil(NoAIHints.sentence([]))
        XCTAssertEqual(NoAIHints.sentence(["every other Tuesday", "except holidays"]),
                       "Without the AI, wait. couldn't work out “every other Tuesday” or “except holidays”. Set it below.")
    }
}
