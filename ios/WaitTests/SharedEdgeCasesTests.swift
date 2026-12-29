import XCTest
@testable import Wait

/// K1 (dragging a shared plan asks first) and L3 (what changed while offline).
final class SharedEdgeCasesTests: XCTestCase {
    private func share(_ kind: Share.Kind = .event, me: String = "going", others: [String]) -> Share {
        Share(id: "s1", kind: kind, createdBy: "cat", myStatus: me,
              members: [Share.Member(id: "cat", name: "Cat", status: me, me: true)]
                + others.enumerated().map { Share.Member(id: "p\($0.offset)", name: "Maya", status: $0.element, me: false) },
              nudgesForMe: [], myNudges: [], event: nil, listName: kind == .list ? "Groceries" : nil)
    }

    func testDraggingAsksOnlyWhenOthersAreOnIt() {
        XCTAssertEqual(CalendarDrag.peopleAffected(by: nil), 0)
        XCTAssertEqual(CalendarDrag.peopleAffected(by: share(others: [])), 0)
        XCTAssertEqual(CalendarDrag.peopleAffected(by: share(others: ["declined"])), 0)
        XCTAssertEqual(CalendarDrag.peopleAffected(by: share(others: ["going", "invited", "declined"])), 2)
        // Not going myself: moving my copy doesn't move theirs.
        XCTAssertEqual(CalendarDrag.peopleAffected(by: share(me: "declined", others: ["going"])), 0)
        XCTAssertEqual(CalendarDrag.peopleAffected(by: share(.list, others: ["going"])), 0)
    }

    func testOfflineNotesAddUpAndClear() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SharedEdgeCasesTests"))
        defaults.removePersistentDomain(forName: "SharedEdgeCasesTests")
        XCTAssertFalse(OfflineChanges.wasOffline(defaults))
        OfflineChanges.markOffline(Date(), defaults)
        XCTAssertTrue(OfflineChanges.wasOffline(defaults))
        OfflineChanges.add(["groceries": .init(count: 2, who: "Maya", at: Date())], defaults)
        OfflineChanges.add(["groceries": .init(count: 1, who: "Maya", at: Date())], defaults)
        let note = try XCTUnwrap(OfflineChanges.note(for: "groceries", defaults))
        XCTAssertEqual(OfflineChanges.text(note), "While you were offline, Maya changed 3 things. The newest change stays.")
        XCTAssertNil(OfflineChanges.note(for: "groceries", now: Date().addingTimeInterval(OfflineChanges.keep + 1), defaults))
        OfflineChanges.clear("groceries", defaults)
        XCTAssertNil(OfflineChanges.note(for: "groceries", defaults))
        OfflineChanges.markOnline(defaults)
        XCTAssertFalse(OfflineChanges.wasOffline(defaults))
    }
}
