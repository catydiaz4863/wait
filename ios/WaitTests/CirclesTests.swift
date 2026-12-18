import XCTest
import GRDB
@testable import Wait

@MainActor
final class CirclesTests: XCTestCase {
    private var store: ItemStore!

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty())
    }

    private let maya = Friends.Friend(id: "a:maya", name: "Maya")
    private let leo = Friends.Friend(id: "a:leo", name: "Leo")
    private let sam = Friends.Friend(id: "a:sam", name: "Sam")

    // MARK: - Saving

    func testSaveCleansAndSyncs() {
        store.save(FriendCircle(name: "  Girls ", emoji: "💅", members: ["a:maya", "a:leo", "a:maya"]))
        XCTAssertEqual(store.circles.map(\.name), ["Girls"])
        XCTAssertEqual(store.circles.first?.members, ["a:maya", "a:leo"])
        XCTAssertEqual(store.pendingChanges().circles.count, 1)
        XCTAssertTrue(store.hasPendingChanges)

        store.markSynced(store.pendingChanges())
        XCTAssertFalse(store.hasPendingChanges)
    }

    func testDeleteHidesItButStillSyncs() throws {
        store.save(FriendCircle(name: "Family", emoji: "🏡"))
        store.markSynced(store.pendingChanges())
        store.deleteCircle(try XCTUnwrap(store.circles.first))
        XCTAssertTrue(store.circles.isEmpty)
        XCTAssertNotNil(store.pendingChanges().circles.first?.deletedAt)
    }

    func testRemovedFriendLeavesEveryCircle() {
        store.save(FriendCircle(name: "Girls", members: ["a:maya", "a:leo"]))
        store.save(FriendCircle(name: "Work", members: ["a:leo"]))
        store.save(FriendCircle(name: "Family", members: ["a:sam"]))
        store.removeFromCircles("a:leo")
        XCTAssertEqual(store.circles.map(\.members), [["a:maya"], [], ["a:sam"]])
    }

    // MARK: - Sync

    func testWireRoundTrip() throws {
        var circle = FriendCircle(name: "Girls", emoji: "💅", members: ["a:maya"])
        circle.createdAt = TestClock.now
        circle.updatedAt = TestClock.now
        let json = String(decoding: try SyncWire.makeEncoder().encode(
            SyncWire.request(since: 0, pending: PendingChanges(circles: [circle]))), as: UTF8.self)
        XCTAssertTrue(json.contains(#""kind":"circle""#), json)

        let data = String(decoding: try SyncWire.makeEncoder().encode(circle), as: UTF8.self)
        let payload = #"{"cursor": 2, "items": [], "events": [], "records": [{"kind": "circle", "data": \#(data)}]}"#
        let response = try SyncWire.makeDecoder().decode(SyncWire.Response.self, from: Data(payload.utf8))
        XCTAssertEqual(response.circles, [circle])

        XCTAssertTrue(store.applyRemote(items: [], events: [], circles: response.circles))
        XCTAssertEqual(store.circles.map(\.name), ["Girls"])
        XCTAssertFalse(store.hasPendingChanges)  // it came from the server
    }

    // MARK: - Inviting (35.4)

    func testOnlyCirclesWithFriendsWhoCanComeShow() {
        let girls = FriendCircle(name: "Girls", members: ["a:maya", "a:gone", "a:leo"])
        let old = FriendCircle(name: "Old", members: ["a:gone"])
        let usable = CircleText.usable([girls, old], available: [maya, leo, sam])
        XCTAssertEqual(usable.map(\.circle.name), ["Girls"])
        XCTAssertEqual(usable.first?.members, ["a:maya", "a:leo"])  // not friends anymore: skipped
    }

    func testChipSaysHowManyWhenSomeoneIsUntapped() {
        let girls = FriendCircle(name: "Girls", emoji: "💅", members: [])
        XCTAssertEqual(CircleText.chip(girls, members: 5, picked: 4, on: true), "💅 Girls · 4 of 5")
        XCTAssertEqual(CircleText.chip(girls, members: 5, picked: 5, on: true), "💅 Girls")
        XCTAssertEqual(CircleText.chip(girls, members: 5, picked: 0, on: false), "💅 Girls")
    }

    func testLeftOutNote() {
        let girls = FriendCircle(name: "Girls", members: ["a:maya", "a:leo", "a:sam"])
        XCTAssertEqual(
            CircleChips.leftOut(selected: ["a:maya", "a:sam"], available: [maya, leo, sam], circles: [girls]),
            "Leo is left out of this one. Your Girls circle stays the same.")
        XCTAssertEqual(
            CircleChips.leftOut(selected: ["a:maya"], available: [maya, leo, sam], circles: [girls]),
            "Leo and Sam are left out of this one. Your Girls circle stays the same.")
        XCTAssertNil(CircleChips.leftOut(selected: [], available: [maya, leo, sam], circles: [girls]))
        XCTAssertNil(CircleChips.leftOut(selected: ["a:maya", "a:leo", "a:sam"], available: [maya, leo, sam], circles: [girls]))
    }

    func testJoinNames() {
        XCTAssertEqual(CircleText.join(["Leo"]), "Leo")
        XCTAssertEqual(CircleText.join(["Leo", "Sam", "Eli"]), "Leo, Sam and Eli")
    }
}
