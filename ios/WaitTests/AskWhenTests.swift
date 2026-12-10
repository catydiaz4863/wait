import XCTest
@testable import Wait

final class AskWhenTests: XCTestCase {
    private func result(_ items: [Item], question: String? = nil) -> CaptureResult {
        CaptureResult(created: items, changes: [], summary: "Added it.", question: question)
    }

    func testReminderWithNoTimeAsksWhenAndMatters() {
        var r = result([Item(title: "Give Alex his earphones back")])
        CaptureMapper.askWhen(said: "Remind me to give Alex his earphones back", result: &r)
        XCTAssertEqual(r.question, CaptureMapper.askWhenQuestion)
        XCTAssertEqual(r.created.first?.importance, .must)
    }

    func testReminderWithATimeDoesNotAsk() {
        var item = Item(title: "Call the pharmacy")
        item.startAt = Date()
        item.timePrecision = .exact
        var r = result([item])
        CaptureMapper.askWhen(said: "remind me to call the pharmacy at 3", result: &r)
        XCTAssertNil(r.question)
    }

    func testSomedayStaysAMaybe() {
        var r = result([Item(title: "Learn piano")])
        CaptureMapper.askWhen(said: "remind me someday to learn piano", result: &r)
        XCTAssertNil(r.question)
        XCTAssertEqual(r.created.first?.importance, .nice)
    }

    func testKeepsTheAIsOwnQuestion() {
        var r = result([Item(title: "Pay Maya back")], question: "How much was it?")
        CaptureMapper.askWhen(said: "recuérdame pagarle a Maya", result: &r)
        XCTAssertEqual(r.question, "How much was it?")
    }

    func testPlainToDoIsLeftAlone() {
        var r = result([Item(title: "Clean the closet")])
        CaptureMapper.askWhen(said: "clean the closet", result: &r)
        XCTAssertNil(r.question)
    }
}
