import XCTest
@testable import Wait

/// Keyword guesses, plus times I parse myself (relative, "at 3", Spanish).
/// Apple's detector ("next Friday", "Dec 12") is checked by hand in the app.
final class QuickGuessTests: XCTestCase {
    func testMoney() {
        let guess = QuickGuess.guess("Pay Priya back $40")
        XCTAssertEqual(guess.kind, .money)
        XCTAssertEqual(guess.importance, .must)
    }

    func testWaitingOn() {
        XCTAssertEqual(QuickGuess.guessKind("waiting on the landlord to call back"), .loop)
        XCTAssertEqual(QuickGuess.guessKind("need to hear back from the clinic"), .loop)
    }

    func testPlans() {
        XCTAssertEqual(QuickGuess.guessKind("brunch with maya"), .plan)
        XCTAssertEqual(QuickGuess.guessKind("photoshoot in january"), .plan)
        XCTAssertNil(QuickGuess.guessKind("buy clothes"))
    }

    func testFirmness() {
        XCTAssertEqual(QuickGuess.guessFirmness("concert tickets saturday"), .locked)
        XCTAssertEqual(QuickGuess.guessFirmness("we might do dinner"), .tentative)
        XCTAssertNil(QuickGuess.guessFirmness("dinner with maya"))
    }

    func testImportance() {
        XCTAssertEqual(QuickGuess.guessImportance("maybe go buy clothes"), .nice)
        XCTAssertEqual(QuickGuess.guessImportance("rent is due friday"), .must)
        XCTAssertNil(QuickGuess.guessImportance("clean the closet"))
        // Asking to be reminded means it matters; only "someday" makes it a maybe.
        XCTAssertEqual(QuickGuess.guessImportance("remind me to call the pharmacy"), .must)
        XCTAssertEqual(QuickGuess.guessImportance("recuérdame pagar el cable"), .must)
        XCTAssertEqual(QuickGuess.guessImportance("remind me someday to learn piano"), .nice)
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

    // MARK: - Times (now = Wed Dec 9, 10:00)

    private func when(_ text: String) -> WhenSelection? {
        QuickGuess.guess(text, now: TestClock.now, calendar: TestClock.calendar).when
    }

    private func exactTime(_ text: String) -> Date? {
        guard let selection = when(text), selection.kind == .custom, selection.mode == .exact else { return nil }
        return selection.date
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        TestClock.date(2026, 12, day, hour, minute)
    }

    func testInSomeTime() {
        XCTAssertEqual(exactTime("i gotta wash the dishes in an hour from now"), at(9, 11))
        XCTAssertEqual(exactTime("call mom in 20 min"), at(9, 10, 20))
        XCTAssertEqual(exactTime("take the chicken out in 5mins"), at(9, 10, 5))
        XCTAssertEqual(exactTime("laundry in half an hour"), at(9, 10, 30))
        XCTAssertEqual(exactTime("leave in an hour and a half"), at(9, 11, 30))
        XCTAssertEqual(exactTime("leave in 1.5 hours"), at(9, 11, 30))
        XCTAssertEqual(exactTime("check the oven in a couple hours"), at(9, 12))
    }

    func testEnSpanish() {
        XCTAssertEqual(exactTime("lavar los platos en una hora"), at(9, 11))
        XCTAssertEqual(exactTime("llamar a mami en 20 minutos"), at(9, 10, 20))
        XCTAssertEqual(exactTime("salir en media hora"), at(9, 10, 30))
        XCTAssertEqual(exactTime("salir en una hora y media"), at(9, 11, 30))
    }

    func testClockTimes() {
        XCTAssertEqual(exactTime("dentist at 3"), at(9, 15))           // 1–6 means the afternoon
        XCTAssertEqual(exactTime("gym at 9"), at(9, 21))               // 9am already passed: tonight
        XCTAssertEqual(exactTime("call at 9:30am"), at(10, 9, 30))     // passed and I said am: tomorrow
        XCTAssertEqual(exactTime("tonight at 8"), at(9, 20))
        XCTAssertEqual(exactTime("tomorrow at 9"), at(10, 9))
        XCTAssertEqual(exactTime("meds @ 11pm"), at(9, 23))
    }

    func testSpanglishTimes() {
        XCTAssertEqual(exactTime("mañana tengo dentist a las 3"), at(10, 15))
        XCTAssertEqual(exactTime("dinner a las 8 de la noche"), at(9, 20))
        XCTAssertEqual(exactTime("cita a la 1 y media"), at(9, 13, 30))
        XCTAssertEqual(exactTime("gym a las 7 de la mañana"), at(10, 7))  // morning, not "tomorrow"
    }

    func testSpanishDays() {
        XCTAssertEqual(when("mañana grocery run")?.kind, .tomorrow)
        XCTAssertEqual(when("hoy lavar ropa")?.kind, .today)
        XCTAssertEqual(when("esta noche movie")?.kind, .tonight)
        XCTAssertEqual(when("pasado mañana call landlord")?.date, TestClock.day(11))
    }

    func testNoTimeMeansNoGuess() {
        XCTAssertNil(when("pay priya back"))
        XCTAssertNil(when("wash the dishes"))
    }
}
