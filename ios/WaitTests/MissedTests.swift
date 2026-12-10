import XCTest
@testable import Wait

/// Missed things: shown the day after (musts for 3 days), then let go quietly.
/// Now = Wed Dec 9 2026, 10:00.
final class MissedTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func on(_ day: Int, _ title: String, must: Bool = false) -> Item {
        var item = Item.on(day, title)
        item.importance = must ? .must : .nice
        return item
    }

    func testYesterdayShowsAndOlderIsLetGo() {
        let yesterday = on(8, "Curbside pickup")
        let older = on(7, "Go to the mall")
        XCTAssertTrue(Missed.stillShows(yesterday, now: now, calendar: calendar))
        XCTAssertFalse(Missed.stillShows(older, now: now, calendar: calendar))
        XCTAssertTrue(Missed.isLetGo(older, now: now, calendar: calendar))
    }

    func testMustsShowForThreeDays() {
        XCTAssertTrue(Missed.stillShows(on(6, "Pay rent", must: true), now: now, calendar: calendar))
        XCTAssertFalse(Missed.stillShows(on(5, "Pay rent", must: true), now: now, calendar: calendar))
    }

    func testTodayDoneAndUndatedArentMissed() {
        var done = on(8, "Done")
        done.status = .done
        XCTAssertFalse(Missed.isPast(on(9, "Today"), now: now, calendar: calendar))
        XCTAssertFalse(Missed.isPast(done, now: now, calendar: calendar))
        XCTAssertFalse(Missed.isPast(Item(title: "Someday"), now: now, calendar: calendar))
    }

    func testCardListsMustsFirstAndSkipsLetGo() {
        let pickup = on(8, "Curbside pickup")
        let rent = on(7, "Pay rent", must: true)
        let call = on(8, "Call mom")
        let shown = Missed.items([pickup, rent, call, on(7, "Mall")], now: now, calendar: calendar, letGo: [call.id])
        XCTAssertEqual(shown.map(\.title), ["Pay rent", "Curbside pickup"])
    }

    func testWaitingOnSomeoneIsNeverMissedAndKeepsItsCheckIns() {
        var landlord = Item(title: "Hear back from landlord")
        landlord.kind = .loop
        landlord.status = .waiting
        landlord.dueAt = TestClock.date(2026, 12, 4, 17)

        XCTAssertFalse(Missed.isPast(landlord, now: now, calendar: calendar))
        let agenda = Agenda.build(from: [landlord], now: now, calendar: calendar)
        XCTAssertTrue(agenda.today.isEmpty)
        XCTAssertEqual(agenda.waiting.map(\.title), ["Hear back from landlord"])
        XCTAssertEqual(Resurfacing.track(for: landlord, now: now, calendar: calendar), .waiting)
    }

    func testAPlaceDoesntRemindMeOfThingsLetGo() {
        let heb = Place(name: "HEB", address: "", latitude: 26.2, longitude: -98.2)
        let tagged = MyPlace(name: "HEB", emoji: "🛒", place: heb)
        var old = on(2, "Curbside pickup")
        old.place = heb
        var fresh = on(8, "Return the cart")
        fresh.place = heb
        let here = Visits.tasks(at: tagged, items: [old, fresh], now: now, calendar: calendar)
        XCTAssertEqual(here.map(\.title), ["Return the cart"])  // yesterday's still counts
    }

    @MainActor
    func testADayOnlyProposalIsntDescribedAtMidnight() {
        var result = CaptureResult(created: [on(12, "Study")], changes: [], summary: nil, question: nil)
        result.proposal = true
        let said = ChatSession.describe(result, undone: false)
        XCTAssertFalse(said.contains("12:00"))
        XCTAssertTrue(said.contains("Study on"))
    }
}
