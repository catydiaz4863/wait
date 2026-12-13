import XCTest
@testable import Wait

final class FriendAskTests: XCTestCase {
    private func ask(_ state: FriendAsk.State, id: String = "ask-1", precision: String = "exact",
                     startsAt: String? = "2026-12-15T22:00:00.000Z") -> FriendAsk {
        FriendAsk(id: id, person: "cat", name: "Cat", title: "Call the landlord",
                  startsAt: startsAt, precision: precision, state: state)
    }

    func testAnAddedAskGoesOnMyListOnce() {
        let steps = AskSync.steps(toMe: [ask(.added)], items: [], made: [])
        guard case .make(let item) = steps.first else { return XCTFail("expected a new to-do") }
        XCTAssertEqual(item.id, "ask-1")
        XCTAssertEqual(item.title, "Call the landlord")
        XCTAssertEqual(item.kind, .task)
        XCTAssertEqual(item.timePrecision, .exact)
        XCTAssertEqual(item.startAt, FriendAsk.parseDate("2026-12-15T22:00:00.000Z"))
        XCTAssertEqual(item.note, "From Cat")
        // Already there and open: nothing to do.
        XCTAssertEqual(AskSync.steps(toMe: [ask(.added)], items: [item], made: ["ask-1"]), [])
    }

    func testAnAskWaitingForAnAnswerIsNotOnMyList() {
        XCTAssertEqual(AskSync.steps(toMe: [ask(.asked), ask(.declined, id: "ask-2")], items: [], made: []), [])
    }

    func testDoneAndRemovedAreReportedBack() {
        var item = AskSync.item(for: ask(.added))
        item.status = .done
        XCTAssertEqual(AskSync.steps(toMe: [ask(.added)], items: [item], made: ["ask-1"]),
                       [.answer(id: "ask-1", answer: "done")])
        item.status = .dropped
        XCTAssertEqual(AskSync.steps(toMe: [ask(.added)], items: [item], made: ["ask-1"]),
                       [.answer(id: "ask-1", answer: "removed")])
        // Deleted: it's gone from my list, and isn't put back.
        XCTAssertEqual(AskSync.steps(toMe: [ask(.added)], items: [], made: ["ask-1"]),
                       [.answer(id: "ask-1", answer: "removed")])
    }

    func testADayWithNoTime() {
        let item = AskSync.item(for: ask(.added, precision: "day", startsAt: "2026-12-19T05:00:00.000Z"))
        XCTAssertEqual(item.timePrecision, .day)
        let none = AskSync.item(for: ask(.added, precision: "none", startsAt: nil))
        XCTAssertEqual(none.timePrecision, .none)
        XCTAssertNil(none.startAt)
    }

    func testDraftWire() {
        var item = Item(title: "Pick up the cake")
        XCTAssertEqual(FriendAskDraft(friendName: "jenny", item: item).wire(to: "j1"),
                       ["id": item.id, "to": "j1", "title": "Pick up the cake", "precision": "none"])
        item.timePrecision = .day
        item.startAt = FriendAsk.parseDate("2026-12-19T05:00:00.000Z")
        let wire = FriendAskDraft(friendName: "jenny", item: item).wire(to: "j1")
        XCTAssertEqual(wire["precision"], "day")
        XCTAssertEqual(wire["startsAt"], "2026-12-19T05:00:00.000Z")
    }

    func testDecodesWhatTheBackendSends() throws {
        let json = #"{"id":"ask-1","person":"cat","name":"Cat","title":"Call the landlord","startsAt":null,"precision":"none","state":"asked","updatedAt":"2026-12-13T10:00:00.000Z"}"#
        let decoded = try JSONDecoder().decode(FriendAsk.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.state, .asked)
        XCTAssertNil(decoded.start)
    }
}
