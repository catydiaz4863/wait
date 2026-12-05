import XCTest
@testable import Wait

/// Keyword guesses only. Date detection uses Apple's detector and today's real date,
/// so it's checked by hand in the app rather than here.
final class QuickGuessTests: XCTestCase {
    func testMoney() {
        let guess = QuickGuess.guess("Pay Hannah back $40")
        XCTAssertEqual(guess.kind, .money)
        XCTAssertEqual(guess.importance, .must)
    }

    func testWaitingOn() {
        XCTAssertEqual(QuickGuess.guessKind("waiting on the landlord to call back"), .loop)
        XCTAssertEqual(QuickGuess.guessKind("need to hear back from the clinic"), .loop)
    }

    func testPlans() {
        XCTAssertEqual(QuickGuess.guessKind("brunch with ana"), .plan)
        XCTAssertEqual(QuickGuess.guessKind("photoshoot in january"), .plan)
        XCTAssertNil(QuickGuess.guessKind("buy clothes"))
    }

    func testFirmness() {
        XCTAssertEqual(QuickGuess.guessFirmness("concert tickets saturday"), .locked)
        XCTAssertEqual(QuickGuess.guessFirmness("we might do dinner"), .tentative)
        XCTAssertNil(QuickGuess.guessFirmness("dinner with ana"))
    }

    func testImportance() {
        XCTAssertEqual(QuickGuess.guessImportance("maybe go buy clothes"), .nice)
        XCTAssertEqual(QuickGuess.guessImportance("rent is due friday"), .must)
        XCTAssertNil(QuickGuess.guessImportance("clean the closet"))
    }

    func testWordBoundaries() {
        XCTAssertTrue(QuickGuess.has("pay the bill", "pay"))
        XCTAssertFalse(QuickGuess.has("paycheck came in", "pay"))
        XCTAssertFalse(QuickGuess.has("update the doc", "date"))
    }

    func testRelativeKeywords() {
        let calendar = TestClock.calendar
        XCTAssertEqual(QuickGuess.guessWhen("drinks tonight", now: TestClock.now, calendar: calendar)?.kind, .tonight)
        XCTAssertEqual(QuickGuess.guessWhen("hang out this weekend", now: TestClock.now, calendar: calendar)?.kind, .weekend)
        XCTAssertNil(QuickGuess.guessWhen("buy clothes", now: TestClock.now, calendar: calendar))
    }

    func testEmptyTextGuessesNothing() {
        XCTAssertEqual(QuickGuess.guess("   "), QuickGuess())
    }
}
