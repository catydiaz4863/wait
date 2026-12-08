import XCTest
import GRDB
@testable import Wait

final class SyncTests: XCTestCase {
    private var database: AppDatabase!
    private var store: ItemStore!

    override func setUpWithError() throws {
        database = try AppDatabase.empty()
        store = ItemStore(database: database)
    }

    private func fixed(_ title: String, updatedDay: Int = 9) -> Item {
        var item = Item(title: title)
        item.createdAt = TestClock.date(2026, 12, 1, 9)
        item.updatedAt = TestClock.date(2026, 12, updatedDay, 10)
        return item
    }

    // MARK: - Pending changes

    func testNewAndChangedThingsArePendingUntilSynced() {
        store.add(Item(title: "Call landlord"))
        var pending = store.pendingChanges()
        XCTAssertEqual(pending.items.map(\.title), ["Call landlord"])
        XCTAssertEqual(pending.events.map(\.kind), [.created])
        XCTAssertTrue(store.hasPendingChanges)

        store.markSynced(pending)
        XCTAssertTrue(store.pendingChanges().isEmpty)
        XCTAssertFalse(store.hasPendingChanges)

        store.complete(store.items[0])
        pending = store.pendingChanges()
        XCTAssertEqual(pending.items.first?.status, .done)
        XCTAssertEqual(pending.events.map(\.kind), [.done])
    }

    func testAnEditDuringASyncStaysPending() {
        store.add(Item(title: "Gym"))
        let sent = store.pendingChanges()
        Thread.sleep(forTimeInterval: 0.01)  // a later edit, at least a millisecond after
        store.update(store.items[0])

        store.markSynced(sent)

        XCTAssertEqual(store.pendingChanges().items.count, 1)
    }

    func testDeleteHidesButKeepsItForTheBackup() {
        store.add(Item(title: "Oops"))
        store.markSynced(store.pendingChanges())

        store.delete(store.items[0])

        XCTAssertTrue(store.items.isEmpty)
        let pending = store.pendingChanges()
        XCTAssertNotNil(pending.items.first?.deletedAt)
        XCTAssertEqual(pending.events.map(\.kind), [.deleted])
    }

    func testMarkAllForSync() {
        store.add(Item(title: "A"))
        store.markSynced(store.pendingChanges())
        store.markAllForSync()
        XCTAssertEqual(store.pendingChanges().items.count, 1)
    }

    // MARK: - Applying what the server sends

    func testNewestEditWins() {
        store.add(fixed("Brunch", updatedDay: 9))
        store.markSynced(store.pendingChanges())
        let local = store.items[0]

        var older = local
        older.title = "Old brunch"
        older.updatedAt = TestClock.date(2026, 12, 8, 10)
        XCTAssertFalse(store.applyRemote(items: [older], events: []))
        XCTAssertEqual(store.items[0].title, "Brunch")

        var newer = local
        newer.title = "Brunch at 11"
        newer.updatedAt = TestClock.date(2026, 12, 10, 10)
        XCTAssertTrue(store.applyRemote(items: [newer], events: []))
        XCTAssertEqual(store.items[0].title, "Brunch at 11")
        XCTAssertTrue(store.pendingChanges().isEmpty, "What came from the server isn't sent back")
    }

    func testRemoteItemsAndEventsArriveWithoutBecomingPending() {
        let item = fixed("From the backup")
        let event = ItemEvent(itemId: item.id, kind: .created, at: item.createdAt)
        let orphan = ItemEvent(itemId: "no-such-item", kind: .created)
        var gone = fixed("Deleted elsewhere")
        gone.deletedAt = gone.updatedAt

        store.applyRemote(items: [item, gone], events: [event, event, orphan])

        XCTAssertEqual(store.items.map(\.title), ["From the backup"])
        XCTAssertTrue(store.pendingChanges().isEmpty)
        let events = try? database.dbQueue.read { db in try ItemEvent.fetchCount(db) }
        XCTAssertEqual(events, 1)
    }

    func testApplyingTheSameThingTwiceChangesNothing() {
        let item = fixed("Brunch")
        XCTAssertTrue(store.applyRemote(items: [item], events: []))
        XCTAssertFalse(store.applyRemote(items: [item], events: []))
    }

    // MARK: - Wire format

    func testRequestUsesFixedWidthUTCDates() throws {
        var item = fixed("Brunch")
        item.deletedAt = TestClock.now
        let request = SyncWire.request(since: 3, pending: PendingChanges(items: [item], events: []))

        let json = String(decoding: try SyncWire.makeEncoder().encode(request), as: UTF8.self)

        // Wed Dec 9 2026, 10:00 New York = 15:00 UTC.
        XCTAssertTrue(json.contains(#""updatedAt":"2026-12-09T15:00:00.000Z""#), json)
        XCTAssertTrue(json.contains(#""deletedAt":"2026-12-09T15:00:00.000Z""#), json)
        XCTAssertTrue(json.contains(#""since":3"#), json)
    }

    func testItemsSurviveTheRoundTrip() throws {
        var item = fixed("Trip to Mexico")
        item.kind = .plan
        item.firmness = .locked
        item.timePrecision = .range
        item.startAt = TestClock.day(20)
        item.endAt = TestClock.day(27)
        item.partOfDay = .evening
        item.nextCheckAt = TestClock.date(2026, 12, 10, 12, 30)
        let event = ItemEvent(itemId: item.id, kind: .created, at: item.createdAt, detail: "hi")

        let payload = """
            {"cursor": 7, "items": [\(try encode(item))], "events": [\(try encode(event))]}
            """
        let response = try SyncWire.makeDecoder().decode(SyncWire.Response.self, from: Data(payload.utf8))

        XCTAssertEqual(response.cursor, 7)
        XCTAssertEqual(response.items, [item])
        XCTAssertEqual(response.events.first?.detail, "hi")
    }

    func testDecodesDatesWithoutMilliseconds() {
        XCTAssertEqual(SyncWire.date(from: "2026-12-09T15:00:00Z"), TestClock.now)
        XCTAssertEqual(SyncWire.date(from: "2026-12-09T15:00:00.000Z"), TestClock.now)
    }

    func testBackendAddressCleanup() {
        XCTAssertEqual(
            SyncConfig.parseURL(" wait-backend.me.workers.dev/health ")?.absoluteString,
            "https://wait-backend.me.workers.dev")
        XCTAssertEqual(
            SyncConfig.parseURL("https://wait-backend.me.workers.dev/")?.absoluteString,
            "https://wait-backend.me.workers.dev")
        XCTAssertNil(SyncConfig.parseURL("not a url"))
    }

    func testExportIsReadableJSON() throws {
        store.add(Item(title: "Pay rent"))
        let data = try store.exportJSON()
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual((object?["items"] as? [Any])?.count, 1)
        XCTAssertEqual((object?["events"] as? [Any])?.count, 1)
    }

    // MARK: - Lists

    func testListsAndEntriesSyncLikeItems() {
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        let eggs = store.addEntry("Eggs", to: groceries)!
        var pending = store.pendingChanges()
        XCTAssertEqual(pending.lists.map(\.name), ["Groceries"])
        XCTAssertEqual(pending.entries.map(\.text), ["Eggs"])

        store.markSynced(pending)
        XCTAssertFalse(store.hasPendingChanges)

        store.toggle(store.entries.first { $0.id == eggs.id }!)
        pending = store.pendingChanges()
        XCTAssertEqual(pending.entries.first?.isDone, true)

        store.markSynced(pending)
        store.delete(store.lists[0])
        pending = store.pendingChanges()
        XCTAssertNotNil(pending.lists.first?.deletedAt)
        XCTAssertNotNil(pending.entries.first?.deletedAt)  // its entries go with it
        XCTAssertTrue(store.lists.isEmpty)
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testNewerRemoteListWinsOlderDoesNot() {
        var list = ItemList(name: "Groceries", kind: .shopping)
        list.updatedAt = TestClock.date(2026, 12, 9, 10)
        XCTAssertTrue(store.applyRemote(items: [], events: [], lists: [list]))
        XCTAssertFalse(store.hasPendingChanges)

        var older = list
        older.name = "Old name"
        older.updatedAt = TestClock.date(2026, 12, 8, 10)
        XCTAssertFalse(store.applyRemote(items: [], events: [], lists: [older]))

        var newer = list
        newer.name = "Food"
        newer.updatedAt = TestClock.date(2026, 12, 10, 10)
        XCTAssertTrue(store.applyRemote(items: [], events: [], lists: [newer]))
        XCTAssertEqual(store.lists.map(\.name), ["Food"])
    }

    func testRecordsOnTheWire() throws {
        var list = ItemList(name: "Groceries", kind: .shopping)
        list.createdAt = TestClock.now  // whole seconds: the wire keeps milliseconds only
        list.updatedAt = TestClock.now
        var entry = ListEntry(listId: list.id, text: "Conditioner", store: "Target")
        entry.updatedAt = TestClock.now
        let request = SyncWire.request(since: 0, pending: PendingChanges(lists: [list], entries: [entry]))
        let json = try encode(request)
        XCTAssertTrue(json.contains(#""kind":"list""#), json)
        XCTAssertTrue(json.contains(#""kind":"listEntry""#), json)
        XCTAssertTrue(json.contains(#""store":"Target""#), json)

        let payload = """
            {"cursor": 3, "items": [], "events": [], "records": [
              {"kind": "list", "data": \(try encode(list))},
              {"kind": "listEntry", "data": \(try encode(entry))},
              {"kind": "somethingNew", "data": {"x": 1}}
            ]}
            """
        let response = try SyncWire.makeDecoder().decode(SyncWire.Response.self, from: Data(payload.utf8))
        XCTAssertEqual(response.lists, [list])
        XCTAssertEqual(response.entries.map(\.text), ["Conditioner"])

        let old = try SyncWire.makeDecoder().decode(
            SyncWire.Response.self, from: Data(#"{"cursor": 1, "items": [], "events": []}"#.utf8))
        XCTAssertTrue(old.lists.isEmpty)  // a backend from before lists still works
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try SyncWire.makeEncoder().encode(value), as: UTF8.self)
    }

    func testBackendBuiltIntoTheApp() {
        let host = SyncConfig.builtInHost(from: ["WaitBackendHost": " wait-backend.me.workers.dev "])
        XCTAssertEqual(host?.absoluteString, "https://wait-backend.me.workers.dev")
        // No Backend.xcconfig: the build leaves it empty (or unexpanded).
        XCTAssertNil(SyncConfig.builtInHost(from: ["WaitBackendHost": ""]))
        XCTAssertNil(SyncConfig.builtInHost(from: ["WaitBackendHost": "$(WAIT_BACKEND_HOST)"]))
        XCTAssertNil(SyncConfig.builtInHost(from: [:]))
    }

    func testSignInNonce() {
        let nonce = Account.makeNonce()
        XCTAssertEqual(nonce.count, 64)
        XCTAssertNotEqual(nonce, Account.makeNonce())
        // What Apple gets; the backend hashes the nonce the same way and compares.
        XCTAssertEqual(Account.sha256("raw-nonce"), "2c5d107938053a2275f022c153c9a71f65ee07754b8bca543ee97a0c3cc66990")
    }
}
