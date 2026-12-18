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

    func testTheSenderDroppedItSoItComesOffMyList() {
        let item = AskSync.item(for: ask(.added))
        XCTAssertEqual(AskSync.steps(toMe: [ask(.cancelled)], items: [item], made: ["ask-1"]), [.remove(id: "ask-1")])
        var done = item
        done.status = .done
        XCTAssertEqual(AskSync.steps(toMe: [ask(.cancelled)], items: [done], made: ["ask-1"]), [])  // already did it
        XCTAssertEqual(AskSync.steps(toMe: [ask(.cancelled)], items: [], made: []), [])  // never on my list
    }

    func testNudgesAndWhatTheySay() {
        var waiting = ask(.asked)
        XCTAssertEqual(waiting.nudgesLeft, 3)
        XCTAssertEqual(waiting.nudgeText(just: false), "Did you see my request: Call the landlord?")
        XCTAssertEqual(waiting.nudgeText(just: true), "👋")
        waiting.nudges = 3
        XCTAssertEqual(waiting.nudgesLeft, 0)
        var planned = ask(.added, precision: "none", startsAt: nil)
        XCTAssertEqual(planned.nudgeText(just: false), "Any news on: Call the landlord?")
        XCTAssertEqual(FriendAskPage.status(planned), "Accepted · no time set")
        planned.nudges = 3
        XCTAssertEqual(FriendAskPage.status(planned), "Accepted · nudged 3 times")
        waiting.createdAt = "2026-12-15T15:00:00.000Z"
        XCTAssertTrue(FriendAskPage.status(waiting).hasPrefix("Not accepted yet · asked Dec 1"), FriendAskPage.status(waiting))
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

final class FriendNameTests: XCTestCase {
    private func friend(_ id: String, _ name: String) -> Friends.Friend { Friends.Friend(id: id, name: name) }

    func testSpelledAnotherWayStillFindsThem() {
        let friends = [friend("c", "Cat"), friend("h", "Hasbanny"), friend("j", "Jenny"), friend("a", "Ángel Ruiz")]
        XCTAssertEqual(Friends.friend(named: "kat", in: friends)?.id, "c")
        XCTAssertEqual(Friends.friend(named: "has bunny", in: friends)?.id, "h")
        XCTAssertEqual(Friends.friend(named: "Hasbani", in: friends)?.id, "h")
        XCTAssertEqual(Friends.friend(named: "jeni", in: friends)?.id, "j")
        XCTAssertEqual(Friends.friend(named: "angel", in: friends)?.id, "a")
        XCTAssertNil(Friends.friend(named: "Leo", in: friends))
    }

    func testNeverGuessesBetweenTwo() {
        let twoAngels = [friend("a1", "Angel Ruiz"), friend("a2", "Angel Soto")]
        XCTAssertNil(Friends.friend(named: "angel", in: twoAngels))
        XCTAssertEqual(Friends.friend(named: "angel soto", in: twoAngels)?.id, "a2")
        // Sounds like two people: ask, don't guess.
        XCTAssertNil(Friends.friend(named: "kat", in: [friend("c", "Cat"), friend("k", "Kate")]))
        // An exact name wins over one that only sounds the same.
        XCTAssertEqual(Friends.friend(named: "cat", in: [friend("c", "Cat"), friend("k", "Kat")])?.id, "c")
    }

    func testSoundKeys() {
        XCTAssertEqual(Friends.soundKey("Cat"), Friends.soundKey("Kat"))
        XCTAssertEqual(Friends.soundKey("Hasbanny"), Friends.soundKey("has bunny"))
        XCTAssertNotEqual(Friends.soundKey("Cat"), Friends.soundKey("Jenny"))
    }

    func testClosestFirstForThePicker() {
        let friends = [friend("j", "Jenny"), friend("h", "Hasbanny"), friend("c", "Cat")]
        XCTAssertEqual(Friends.closest(to: "hasbuny", in: friends).map(\.id), ["h", "j", "c"])
    }
}
