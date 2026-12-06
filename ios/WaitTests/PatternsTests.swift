import XCTest
@testable import Wait

/// What wait. notices, and Siri's quick add. Now = Wed Dec 9 2026, 10:00 New York.
final class PatternsTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func moved(_ item: Item, daysAgo: Int, detail: String? = nil) -> ItemEvent {
        ItemEvent(itemId: item.id, kind: .rescheduled,
                  at: calendar.date(byAdding: .day, value: -daysAgo, to: now)!, detail: detail)
    }

    private func done(_ title: String = "Thing", on day: Int, month: Int = 12) -> Item {
        var item = Item(title: title)
        item.status = .done
        item.completedAt = TestClock.date(2026, month, day, 15)
        return item
    }

    // MARK: Keeps moving

    func testNoticesSomethingIMoveALot() {
        let dentist = Item.on(12, "Dentist")
        let laundry = Item.on(10, "Laundry")
        let events = [moved(dentist, daysAgo: 1), moved(dentist, daysAgo: 3), moved(dentist, daysAgo: 5),
                      moved(laundry, daysAgo: 1), moved(laundry, daysAgo: 2)]
        let insights = Patterns.keepsMoving(items: [dentist, laundry], events: events, now: now, calendar: calendar)
        XCTAssertEqual(insights.map(\.kind), [.keepsMoving(dentist, times: 3)])
        XCTAssertEqual(insights.first?.title, "\u{201C}Dentist\u{201D} keeps moving")
        XCTAssertFalse(insights.first?.isNews ?? true)
    }

    func testOnlyMyMovesCount() {
        let dentist = Item.on(12, "Dentist")
        let events = [moved(dentist, daysAgo: 1), moved(dentist, daysAgo: 2, detail: "auto"),
                      moved(dentist, daysAgo: 3, detail: "picked a time"), moved(dentist, daysAgo: 4, detail: "undo"),
                      moved(dentist, daysAgo: 90), moved(dentist, daysAgo: 5, detail: "ai")]
        XCTAssertTrue(Patterns.keepsMoving(items: [dentist], events: events, now: now, calendar: calendar).isEmpty)
    }

    func testDoneThingsDontNag() {
        var dentist = Item.on(12, "Dentist")
        dentist.status = .done
        let events = (1...4).map { moved(dentist, daysAgo: $0) }
        XCTAssertTrue(Patterns.keepsMoving(items: [dentist], events: events, now: now, calendar: calendar).isEmpty)
    }

    func testMovingAgainShowsItAgain() {
        let dentist = Item.on(12, "Dentist")
        let three = Patterns.keepsMoving(items: [dentist], events: (1...3).map { moved(dentist, daysAgo: $0) },
                                         now: now, calendar: calendar)
        let four = Patterns.keepsMoving(items: [dentist], events: (1...4).map { moved(dentist, daysAgo: $0) },
                                        now: now, calendar: calendar)
        XCTAssertNotEqual(three.first?.id, four.first?.id)
    }

    func testEditingTheDayCountsAsAMove() throws {
        let database = try AppDatabase.empty()
        let store = ItemStore(database: database, calendar: calendar)
        var item = Item.on(12, "Dentist")
        store.add(item)
        item.startAt = TestClock.day(14)
        store.update(item)
        item.title = "Dentist (cleaning)"
        store.update(item)
        let kinds = try database.dbQueue.read { db in
            try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid").map(\.kind)
        }
        XCTAssertEqual(kinds, [.created, .rescheduled, .edited])
    }

    func testDismissHidesUntilItChanges() throws {
        let defaults = UserDefaults(suiteName: "PatternsTests.\(UUID())")!
        let store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
        let dentist = Item.on(12, "Dentist")
        store.add(dentist)
        var moving = dentist
        for day in [13, 14, 15] {
            moving.startAt = TestClock.day(day)
            store.update(moving)
        }
        let soon = Date().addingTimeInterval(60)  // the moves were just logged with the real clock
        let insight = try XCTUnwrap(store.insights(now: soon, calendar: calendar, defaults: defaults).first)
        XCTAssertEqual(insight.kind, .keepsMoving(store.items[0], times: 3))
        store.dismiss(insight, defaults: defaults)
        XCTAssertTrue(store.insights(now: soon, calendar: calendar, defaults: defaults).isEmpty)
    }

    // MARK: Good news

    func testBestDayNeedsEnoughAndALead() {
        // Wednesdays: Nov 18, 25, Dec 2 (×3 each); a few on other days.
        var items = [18, 25, 2].flatMap { day -> [Item] in
            let month = day == 2 ? 12 : 11
            return (0..<3).map { _ in done(on: day, month: month) }
        }
        items += [done(on: 30, month: 11), done(on: 1), done(on: 3)]  // Mon, Tue, Thu
        XCTAssertEqual(items.count, 12)
        let best = Patterns.bestDay(items: items, now: now, calendar: calendar)
        XCTAssertEqual(best?.kind, .bestDay(weekday: "Wednesday", count: 9))
        XCTAssertTrue(best?.isNews ?? false)

        XCTAssertNil(Patterns.bestDay(items: Array(items.prefix(11)), now: now, calendar: calendar))  // too little
    }

    func testBestDayNeedsAClearWinner() {
        // 6 on Wednesdays, 6 on Thursdays: no clear best.
        let items = (0..<6).map { _ in done(on: 2) } + (0..<6).map { _ in done(on: 3) }
        XCTAssertNil(Patterns.bestDay(items: items, now: now, calendar: calendar))
    }

    func testGoodWeekOnlyWhenItsUp() {
        let thisWeek = (3...8).map { done(on: $0) }  // 6
        let lastWeek = (26...29).map { done(on: $0, month: 11) }  // 4
        XCTAssertEqual(Patterns.goodWeek(items: thisWeek + lastWeek, now: now, calendar: calendar)?.kind,
                       .goodWeek(thisWeek: 6, lastWeek: 4))
        let busyLastWeek = (24...30).map { done(on: $0, month: 11) }  // 7
        XCTAssertNil(Patterns.goodWeek(items: thisWeek + busyLastWeek, now: now, calendar: calendar))
        XCTAssertNil(Patterns.goodWeek(items: Array(thisWeek.prefix(4)), now: now, calendar: calendar))
    }

    func testDecisionsComeBeforeGoodNews() {
        let dentist = Item.on(12, "Dentist")
        let items = [dentist] + (3...8).map { done(on: $0) }
        let insights = Patterns.insights(
            items: items, events: (1...3).map { moved(dentist, daysAgo: $0) }, now: now, calendar: calendar)
        XCTAssertEqual(insights.map(\.isNews), [false, true])
    }

    // MARK: Siri

    func testQuickAddGuessesLikeTheEditor() throws {
        let item = try XCTUnwrap(QuickAdd.item(from: "  call the dentist tomorrow  ", now: now, calendar: calendar))
        XCTAssertEqual(item.startAt.map { calendar.startOfDay(for: $0) }, TestClock.day(10))
        XCTAssertFalse(item.title.lowercased().contains("tomorrow"))
        XCTAssertNil(item.keepPrivate)
        XCTAssertEqual(QuickAdd.confirmation(item, now: now, calendar: calendar),
                       "Added \u{201C}\(item.title)\u{201D} for tomorrow.")

        XCTAssertNil(QuickAdd.item(from: "   ", now: now, calendar: calendar))
        XCTAssertEqual(QuickAdd.item(from: "lab results", keepPrivate: true, now: now, calendar: calendar)?.keepPrivate, true)
    }

    func testQuickAddConfirmationWithoutADate() {
        let item = Item(title: "Buy stamps")
        XCTAssertEqual(QuickAdd.confirmation(item, now: now, calendar: calendar), "Added \u{201C}Buy stamps\u{201D}.")
    }

    @MainActor
    func testSiriSaysWhatHappened() {
        let added = CaptureResult(created: [Item(title: "Milk")], changes: [], summary: "Added milk.", question: nil)
        XCTAssertEqual(SiriCapture.spoken(added), "Added milk.")

        var answered = CaptureResult(created: [], changes: [], summary: nil, question: nil)
        answered.answer = "You're free after 6."
        XCTAssertEqual(SiriCapture.spoken(answered), "You're free after 6.")

        let unsure = CaptureResult(created: [], changes: [], summary: nil, question: "Which Ana?")
        XCTAssertEqual(SiriCapture.spoken(unsure), "Which Ana? Open wait. to answer.")
    }
}
