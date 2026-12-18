import XCTest
import GRDB
@testable import Wait

/// Shared events and lists on this phone: invites, going, both editing, saying no,
/// and keeping shared things out of my private backup.
final class ShareTests: XCTestCase {
    private var store: ItemStore!

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty())
    }

    private func group(_ id: String, kind: String = "event", status: String, cancelled: Bool = false,
                       nudgesForMe: [Share.NudgeForMe] = []) -> SyncWire.RemoteGroup {
        SyncWire.RemoteGroup(
            id: id, kind: kind, createdBy: "angel", cancelled: cancelled, myStatus: status,
            members: [
                Share.Member(id: "angel", name: "Angel", status: "going", me: false),
                Share.Member(id: "me", name: "Cat", status: status, me: true),
            ],
            nudgesForMe: nudgesForMe, myNudges: [])
    }

    private func eventRow(_ id: String, title: String = "Date night", hour: Int = 17,
                          updated: Date = TestClock.date(2026, 12, 9, 10), deleted: Bool = false) throws -> SyncWire.RemoteShareRow {
        let json = """
            {"kind": "event", "id": "\(id)", "groupId": "\(id)", "deleted": \(deleted), "data": {
              "id": "\(id)", "title": "\(title)", "kind": "plan", "timePrecision": "exact",
              "startAt": "\(SyncWire.string(from: TestClock.date(2026, 12, 12, hour)))",
              "updatedAt": "\(SyncWire.string(from: updated))"}}
            """
        return try SyncWire.makeDecoder().decode(SyncWire.RemoteShareRow.self, from: Data(json.utf8))
    }

    func testAnInviteIsntOnMyCalendarUntilImGoing() throws {
        store.applyShares(groups: [group("date", status: "invited")], rows: [try eventRow("date")])
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(store.invites.map { $0.event?.title }, ["Date night"])
        XCTAssertEqual(store.invites.first?.inviter?.displayName, "Angel")

        store.applyShares(groups: [group("date", status: "going")], rows: [try eventRow("date")])
        XCTAssertEqual(store.items.map(\.title), ["Date night"])
        XCTAssertTrue(store.invites.isEmpty)
        XCTAssertTrue(store.isShared("date"))
        // Came from the backend: nothing to send back.
        XCTAssertTrue(store.pendingChanges().sharedItems.isEmpty)
    }

    func testTheirChangeMovesMineButKeepsWhatsMine() throws {
        store.applyShares(groups: [group("date", status: "going")], rows: [try eventRow("date")])
        store.complete(store.items[0])
        store.markSynced(store.pendingChanges())

        // Angel moves it to 6, later than my edit.
        store.applyShares(groups: [], rows: [
            try eventRow("date", title: "Date night!", hour: 18, updated: TestClock.date(2030, 1, 1)),
        ])
        XCTAssertEqual(store.items[0].startAt, TestClock.date(2026, 12, 12, 18))
        XCTAssertEqual(store.items[0].title, "Date night!")
        XCTAssertEqual(store.items[0].status, .done)

        // An older change doesn't win.
        store.applyShares(groups: [], rows: [try eventRow("date", title: "Old", updated: TestClock.date(2029, 1, 1))])
        XCTAssertEqual(store.items[0].title, "Date night!")
    }

    func testMyChangeGoesToTheShareNotMyBackupAndSaysWhatChanged() throws {
        store.applyShares(groups: [group("date", status: "going")], rows: [try eventRow("date")])
        var mine = store.items[0]
        mine.startAt = TestClock.date(2026, 12, 12, 18)
        store.update(mine)

        let pending = store.pendingChanges()
        XCTAssertTrue(pending.items.isEmpty)
        XCTAssertEqual(pending.sharedItems.map(\.id), ["date"])
        let push = try XCTUnwrap(SyncWire.request(since: 0, pending: pending).shares.first)
        XCTAssertEqual(push.kind, "event")
        XCTAssertEqual(push.groupId, "date")
        XCTAssertTrue(push.announce?.hasPrefix("Now ") == true, push.announce ?? "nil")
        XCTAssertTrue(push.announce?.contains("(was ") == true)

        // Only the shared fields travel.
        let json = String(decoding: try SyncWire.makeEncoder().encode(push), as: UTF8.self)
        XCTAssertFalse(json.contains("status"))
        XCTAssertFalse(json.contains("importance"))
    }

    func testSayingNoOrCancellingTakesItOffThisPhone() throws {
        // "Take it off" (36.6): gone from this phone.
        store.applyShares(groups: [group("date", status: "going")], rows: [try eventRow("date")])
        store.applyShares(groups: [group("date", status: "declined")], rows: [], keepCantGo: false)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.pendingChanges().items.isEmpty)
        XCTAssertTrue(store.pendingChanges().sharedItems.isEmpty)

        store.applyShares(groups: [group("movie", status: "going")], rows: [try eventRow("movie")])
        store.applyShares(groups: [group("movie", status: "going", cancelled: true)], rows: [])
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertNil(store.share(for: "movie"))
    }

    func testCantGoKeepsItCrossedOutAndICanChangeMyMind() throws {
        store.applyShares(groups: [group("date", status: "going")], rows: [try eventRow("date")])
        store.applyShares(groups: [group("date", status: "declined")], rows: [], keepCantGo: true)
        XCTAssertEqual(store.items.map(\.crossedOut), [true])
        XCTAssertEqual(store.items.first?.status, .dropped)
        XCTAssertTrue(store.items[0].showsOnCalendar)
        // Still known, so I can say yes again without a new invite.
        XCTAssertNotNil(store.share(for: "date"))
        XCTAssertTrue(store.pendingChanges().sharedItems.isEmpty)

        store.applyShares(groups: [group("date", status: "maybe")], rows: [])
        XCTAssertNil(store.items.first?.crossedOut)
        XCTAssertEqual(store.items.first?.firmness, .tentative)
    }

    func testASharedListAndItsEntries() throws {
        let rows = try [
            #"{"kind": "list", "id": "groc", "groupId": "groc", "deleted": false, "data": {"id": "groc", "name": "Groceries", "kind": "shopping", "updatedAt": "2026-12-09T15:00:00.000Z"}}"#,
            #"{"kind": "listEntry", "id": "eggs", "groupId": "groc", "deleted": false, "data": {"id": "eggs", "listId": "groc", "text": "Eggs", "isDone": false, "createdAt": "2026-12-09T15:00:00.000Z", "updatedAt": "2026-12-09T15:00:00.000Z"}}"#,
        ].map { try SyncWire.makeDecoder().decode(SyncWire.RemoteShareRow.self, from: Data($0.utf8)) }
        store.applyShares(groups: [group("groc", kind: "list", status: "going")], rows: rows)
        XCTAssertEqual(store.lists.map(\.name), ["Groceries"])
        XCTAssertEqual(store.entries.map(\.text), ["Eggs"])

        store.addEntry("Tortillas", to: store.lists[0])
        let pending = store.pendingChanges()
        XCTAssertTrue(pending.entries.isEmpty)
        XCTAssertEqual(pending.sharedEntries.map(\.text), ["Tortillas"])
    }

    func testMyOwnThingsStayPrivate() {
        store.add(Item(title: "Therapy"))
        let pending = store.pendingChanges()
        XCTAssertEqual(pending.items.map(\.title), ["Therapy"])
        XCTAssertTrue(pending.sharedItems.isEmpty)
        XCTAssertTrue(SyncWire.request(since: 0, pending: pending).shares.isEmpty)
    }

    func testScheduledNudgesBecomeMyReminders() throws {
        let nudge = Share.NudgeForMe(from: "angel", fromName: "Angel", minutesBefore: [10_080, 1_440])
        store.applyShares(groups: [group("date", status: "going", nudgesForMe: [nudge])], rows: [try eventRow("date")])
        var rules = NotificationRules()
        rules.quietStartHour = 22
        rules.quietEndHour = 7
        let planned = ShareNudges.planned(
            shares: store.shares, items: store.items, now: TestClock.date(2026, 12, 1, 9), rules: rules,
            calendar: TestClock.calendar)
        XCTAssertEqual(planned.map(\.fireDate), [TestClock.date(2026, 12, 5, 17), TestClock.date(2026, 12, 11, 17)])
        XCTAssertEqual(planned.first?.title, "👋 From Angel")
        XCTAssertTrue(planned.first?.body.hasPrefix("Don't forget: Date night") == true)

        // Past ones, and done plans, don't ring.
        XCTAssertEqual(ShareNudges.planned(
            shares: store.shares, items: store.items, now: TestClock.date(2026, 12, 6, 9), rules: rules,
            calendar: TestClock.calendar).count, 1)
        store.complete(store.items[0])
        XCTAssertTrue(ShareNudges.planned(
            shares: store.shares, items: store.items, now: TestClock.date(2026, 12, 1, 9), rules: rules,
            calendar: TestClock.calendar).isEmpty)
    }

    func testChangeTextOnlyWhenTheTimeMoved() {
        var item = Item(title: "Date night")
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, 12, 17)
        let before = SharedEvent(item)
        item.title = "Date night ❤️"
        XCTAssertNil(SharedEvent(item).change(from: before, calendar: TestClock.calendar))
        item.startAt = TestClock.date(2026, 12, 13, 18)
        let text = SharedEvent(item).change(from: before, calendar: TestClock.calendar)
        XCTAssertTrue(text?.hasPrefix("Now Sun, Dec 13") == true, text ?? "nil")
        XCTAssertTrue(text?.contains("(was Sat, Dec 12") == true, text ?? "nil")
    }
}

final class FriendMatchingTests: XCTestCase {
    private let friends = [
        Friends.Friend(id: "a", name: "Ángel Ruiz"),
        Friends.Friend(id: "b", name: "Sam"),
        Friends.Friend(id: "c", name: nil),
    ]

    func testAccentsAndCaseDontMatter() {
        XCTAssertEqual(Friends.matching("an", in: friends).map(\.id), ["a"])
        XCTAssertEqual(Friends.matching("ÁN", in: friends).map(\.id), ["a"])
        XCTAssertEqual(Friends.matching("ruiz", in: friends).map(\.id), ["a"])
    }

    func testNameInAPlanFindsTheFriend() {
        XCTAssertEqual(Friends.friend(named: "Angel", in: friends)?.id, "a")
        XCTAssertEqual(Friends.friend(named: "angel ruiz", in: friends)?.id, "a")
        XCTAssertEqual(Friends.friend(named: " sam ", in: friends)?.id, "b")
        XCTAssertNil(Friends.friend(named: "An", in: friends))
        XCTAssertNil(Friends.friend(named: "Maya", in: friends))
    }

    func testTwoFriendsWithTheSameNameInviteNobody() {
        let two = friends + [Friends.Friend(id: "d", name: "Angel Diaz")]
        XCTAssertNil(Friends.friend(named: "Angel", in: two))
        XCTAssertEqual(Friends.friend(named: "Angel Diaz", in: two)?.id, "d")
    }

    func testOnlyOpenDatedOneOffsCanBeShared() {
        var item = Item(title: "Movie night")
        XCTAssertFalse(Friends.canShare(item))
        item.startAt = Date()
        item.timePrecision = .exact
        XCTAssertTrue(Friends.canShare(item))
        item.repeatRule = RepeatRule(unit: .week)
        XCTAssertFalse(Friends.canShare(item))
    }

    func testNamelessFriendIsFoundAsAFriend() {
        XCTAssertEqual(Friends.matching("friend", in: friends).map(\.id), ["c"])
        XCTAssertTrue(Friends.matching("  ", in: friends).isEmpty)
        XCTAssertTrue(Friends.matching("zz", in: friends).isEmpty)
    }
}
