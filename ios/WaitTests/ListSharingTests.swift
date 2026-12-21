import XCTest
import GRDB
@testable import Wait

/// Shared lists that do more (48.4, 48.10, 48.11): who did what, "I'll get it",
/// can see only, and gifts kept from the person they're for.
final class ListSharingTests: XCTestCase {
    private var store: ItemStore!

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty())
        store.personKey = "cat"
    }

    private func group(_ id: String, createdBy: String = "angel", viewOnly: Bool? = nil) -> SyncWire.RemoteGroup {
        SyncWire.RemoteGroup(
            id: id, kind: "list", createdBy: createdBy, cancelled: false, viewOnly: viewOnly, myStatus: "going",
            members: [
                Share.Member(id: "angel", name: "Angel", status: "going", me: false),
                Share.Member(id: "cat", name: "Cat", status: "going", me: true),
            ],
            nudgesForMe: [], myNudges: [])
    }

    private func rows(_ json: [String]) throws -> [SyncWire.RemoteShareRow] {
        try json.map { try SyncWire.makeDecoder().decode(SyncWire.RemoteShareRow.self, from: Data($0.utf8)) }
    }

    private func sharedGroceries(viewOnly: Bool? = nil, createdBy: String = "angel") throws {
        store.applyShares(groups: [group("groc", createdBy: createdBy, viewOnly: viewOnly)], rows: try rows([
            #"{"kind": "list", "id": "groc", "groupId": "groc", "deleted": false, "data": {"id": "groc", "name": "Groceries", "kind": "shopping", "updatedAt": "2026-12-09T15:00:00.000Z"}}"#,
            #"{"kind": "listEntry", "id": "eggs", "groupId": "groc", "deleted": false, "data": {"id": "eggs", "listId": "groc", "text": "Eggs", "isDone": false, "createdAt": "2026-12-09T15:00:00.000Z", "updatedAt": "2026-12-09T15:00:00.000Z"}}"#,
        ]))
    }

    // MARK: Who did what

    func testAddingAndCheckingOffRemembersWho() throws {
        try sharedGroceries()
        let added = try XCTUnwrap(store.addEntry("Tortillas", to: store.lists[0]))
        XCTAssertEqual(added.addedBy, "cat")

        store.toggle(added)
        XCTAssertEqual(store.entries.first { $0.id == added.id }?.doneBy, "cat")
        store.toggle(try XCTUnwrap(store.entries.first { $0.id == added.id }))
        XCTAssertNil(store.entries.first { $0.id == added.id }?.doneBy)
    }

    // MARK: I'll get it

    func testClaimOnOffAndOnAgain() throws {
        try sharedGroceries()
        let eggs = try XCTUnwrap(store.entries.first)

        store.toggleClaim(eggs)
        XCTAssertTrue(store.isClaimedByMe(eggs))
        XCTAssertEqual(store.claims(on: eggs).first?.id, "c-cat-eggs")
        XCTAssertEqual(store.pendingChanges().sharedClaims.map(\.id), ["c-cat-eggs"])

        store.toggleClaim(eggs)
        XCTAssertFalse(store.isClaimedByMe(eggs))
        XCTAssertTrue(store.claims(on: eggs).isEmpty)

        store.toggleClaim(eggs)
        XCTAssertTrue(store.isClaimedByMe(eggs))
    }

    func testClaimTravelsAsAClaim() throws {
        let claim = ListClaim(listId: "groc", entryId: "eggs", by: "cat", forAccount: "angel", now: TestClock.now)
        let data = try SyncWire.makeEncoder().encode(SyncWire.SharePush.claim(claim))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["kind"] as? String, "claim")
        XCTAssertEqual(json["id"] as? String, "c-cat-eggs")
        XCTAssertEqual(json["groupId"] as? String, "groc")
        let body = try XCTUnwrap(json["data"] as? [String: Any])
        XCTAssertEqual(body["entryId"] as? String, "eggs")
        XCTAssertEqual(body["by"] as? String, "cat")
        XCTAssertEqual(body["forAccount"] as? String, "angel")
    }

    func testSomeoneElsesClaimArrivesAndGoes() throws {
        try sharedGroceries()
        let eggs = try XCTUnwrap(store.entries.first)
        let claim = #"{"kind": "claim", "id": "c-angel-eggs", "groupId": "groc", "deleted": false, "data": {"entryId": "eggs", "by": "angel"}}"#
        store.applyShares(groups: [], rows: try rows([claim]))
        XCTAssertEqual(store.claims(on: eggs).map(\.by), ["angel"])
        XCTAssertFalse(store.isClaimedByMe(eggs))

        let gone = claim.replacingOccurrences(of: #""deleted": false"#, with: #""deleted": true"#)
        store.applyShares(groups: [], rows: try rows([gone]))
        XCTAssertTrue(store.claims(on: eggs).isEmpty)
    }

    func testMyUnsentClaimWinsOverAnOldCopy() throws {
        try sharedGroceries()
        let eggs = try XCTUnwrap(store.entries.first)
        store.toggleClaim(eggs)
        store.applyShares(groups: [], rows: try rows([
            #"{"kind": "claim", "id": "c-cat-eggs", "groupId": "groc", "deleted": true, "data": {"entryId": "eggs", "by": "cat"}}"#,
        ]))
        XCTAssertTrue(store.isClaimedByMe(eggs))
    }

    // MARK: Can see only

    func testCanSeeOnlyIsForEveryoneButWhoSharedIt() throws {
        try sharedGroceries(viewOnly: true)
        let share = try XCTUnwrap(store.share(for: "groc"))
        XCTAssertEqual(share.viewOnly, true)
        XCTAssertFalse(share.isMine)
        XCTAssertTrue(share.looksOnly)

        try sharedGroceries(viewOnly: true, createdBy: "cat")
        let mine = try XCTUnwrap(store.share(for: "groc"))
        XCTAssertTrue(mine.isMine)
        XCTAssertFalse(mine.looksOnly)

        try sharedGroceries(viewOnly: false)
        XCTAssertFalse(try XCTUnwrap(store.share(for: "groc")).looksOnly)
    }

    func testLeavingAListHidesItsClaims() throws {
        try sharedGroceries()
        let eggs = try XCTUnwrap(store.entries.first)
        store.toggleClaim(eggs)
        store.applyShares(groups: [], rows: try rows([
            #"{"kind": "list", "id": "groc", "groupId": "groc", "deleted": true, "data": {"id": "groc", "name": "Groceries", "kind": "shopping", "updatedAt": "2026-12-09T16:00:00.000Z"}}"#,
        ]))
        XCTAssertTrue(store.claims.allSatisfy { $0.deletedAt != nil })
    }

    // MARK: Gifts

    func testAGiftsPersonIsSavedOnTheEntryAndTheClaim() throws {
        try sharedGroceries()
        var eggs = try XCTUnwrap(store.entries.first)
        eggs.forAccount = "angel"
        eggs.forWho = "Angel"
        store.update(eggs)
        let saved = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(saved.forAccount, "angel")

        store.toggleClaim(saved)
        XCTAssertEqual(store.claims(on: saved).first?.forAccount, "angel")
    }

    // MARK: Circles

    @MainActor
    func testCirclesRememberTheirLists() {
        let defaults = UserDefaults(suiteName: "ListSharingTests")!
        defaults.removePersistentDomain(forName: "ListSharingTests")
        Friends.shared.remember(circles: ["fam"], for: "groc", defaults)
        Friends.shared.remember(circles: ["fam", "work"], for: "gifts", defaults)
        let all = defaults.dictionary(forKey: Friends.circleListsKey) as? [String: [String]]
        XCTAssertEqual(all?["groc"], ["fam"])
        XCTAssertEqual(Set(all?["gifts"] ?? []), ["fam", "work"])
    }
}
