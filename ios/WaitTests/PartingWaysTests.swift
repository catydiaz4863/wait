import XCTest
@testable import Wait

/// Blocking and unfriending (B1, B2), same-name tags (O9) and "Everything for 24 hours" (F5).
@MainActor
final class PartingWaysTests: XCTestCase {
    func testAnOccasionFromSomeoneIPartedWaysWithLeavesMyCalendar() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        var theirs = Item(title: "Posada 🎄")
        theirs.id = PlanCalendar.prefix("p-hers") + "abcd1234"
        var mine = Item(title: "Brunch")
        mine.id = PlanCalendar.prefix("p-mine") + "abcd1234"
        store.add([theirs, mine], detail: "shared plan")

        PlanCalendar.removeGone(["p-hers"], store: store)
        let left = store.items.filter { $0.deletedAt == nil }.map(\.id)
        XCTAssertFalse(left.contains(theirs.id))
        XCTAssertTrue(left.contains(mine.id))
    }

    func testTwoPeopleWithTheSameNameCarryATag() throws {
        let json = ##"{"id":"a:c1","accountId":"c1","name":"Cat","guest":false,"host":false,"voted":true,"tag":"#0420"}"##
        let person = try JSONDecoder().decode(SharedPlan.Person.self, from: Data(json.utf8))
        XCTAssertEqual(person.tag, "#0420")
        let plain = #"{"id":"a:c2","accountId":"c2","name":"Angel","guest":false,"host":false,"voted":true}"#
        XCTAssertNil(try JSONDecoder().decode(SharedPlan.Person.self, from: Data(plain.utf8)).tag)
    }

    func testADayLongShareSaysWhenItEnds() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        XCTAssertFalse(FriendLevelRow.untilText(now, now: now, calendar: calendar).hasPrefix("tomorrow"))
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        XCTAssertTrue(FriendLevelRow.untilText(tomorrow, now: now, calendar: calendar).hasPrefix("tomorrow "))
        let later2 = calendar.date(byAdding: .day, value: 3, to: now)!
        XCTAssertFalse(FriendLevelRow.untilText(later2, now: now, calendar: calendar).hasPrefix("tomorrow"))
    }
}
