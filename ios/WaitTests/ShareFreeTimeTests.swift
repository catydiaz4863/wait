import XCTest
@testable import Wait

/// "Share when I'm free": busy times, free times, both free. Now = Wed Dec 9 2026, 10:00.
final class ShareFreeTimeTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now
    private let english = Locale(identifier: "en_US")

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { TestClock.date(2026, 12, day, hour, minute) }
    private func block(_ day: Int, _ from: Int, _ to: Int) -> FreeTime.Block { .init(start: at(day, from), end: at(day, to)) }

    private func plan(_ day: Int, _ from: Int, _ to: Int) -> Item {
        var item = Item(title: "Secret dentist")
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = at(day, from)
        item.endAt = at(day, to)
        return item
    }

    func testBusyIsOnlyStartAndEndMergedForTheComingWeek() {
        let items = [plan(9, 12, 14), plan(9, 13, 15), plan(30, 9, 10), plan(8, 9, 10)]
        let busy = FreeTime.busy(items, now: now, calendar: calendar)
        XCTAssertEqual(busy, [block(9, 12, 15)])
        // What goes out is numbers only: no titles, places or people.
        let wire = FreeTime.wire(busy)
        XCTAssertEqual(wire, [FreeTime.Wire(start: Int(at(9, 12).timeIntervalSince1970), end: Int(at(9, 15).timeIntervalSince1970))])
        XCTAssertEqual(FreeTime.blocks(wire), busy)
    }

    func testFreeIsAnHourOrMoreBetween8And10() {
        let busy = [block(9, 12, 15), block(9, 15, 21), block(10, 8, 22)]
        let free = FreeTime.free(busy: busy, now: now, calendar: calendar)
        // Today: 10–12 (from now), and 9–10 PM. Tomorrow: nothing. Then whole days.
        XCTAssertEqual(Array(free.prefix(3)), [block(9, 10, 12), block(9, 21, 22), block(11, 8, 22)])
        XCTAssertEqual(free.count, 2 + 5)
        // Less than an hour doesn't count.
        let short = FreeTime.free(busy: [block(9, 10, 21), .init(start: at(9, 21, 30), end: at(9, 22))], now: now, calendar: calendar)
        XCTAssertFalse(short.contains { calendar.isDate($0.start, inSameDayAs: now) })
    }

    func testBothFreeAndTheWords() {
        let mine = [block(12, 8, 14)]
        let theirs = [block(12, 18, 22)]
        let both = FreeTime.bothFree(mine: mine, theirs: theirs, now: now, calendar: calendar)
        let saturday = both.first { calendar.isDate($0.start, inSameDayAs: at(12, 0)) }
        XCTAssertEqual(saturday, block(12, 14, 18))
        XCTAssertEqual(FreeTime.range(block(12, 14, 18), calendar: calendar, locale: english), "2 – 6 PM")
        XCTAssertEqual(FreeTime.range(block(12, 11, 13), calendar: calendar, locale: english), "11 AM – 1 PM")
        XCTAssertEqual(FreeTime.range(.init(start: at(9, 18, 30), end: at(9, 20)), calendar: calendar, locale: english), "6:30 – 8 PM")
        XCTAssertEqual(FreeTime.day(at(12, 14), now: now, calendar: calendar, locale: english), "Sat")
        XCTAssertEqual(FreeTime.day(at(10, 14), now: now, calendar: calendar, locale: english), "Tomorrow")
        XCTAssertEqual(FreeTime.emoji(block(12, 14, 18), calendar: calendar), "🥂")
        XCTAssertEqual(FreeTime.emoji(block(9, 18, 20), calendar: calendar), "🍝")
    }

    func testAskMakesAPlanWithThemOfUpToTwoHours() {
        let item = FreeTime.hangOut(with: "Jenny", in: block(12, 14, 18))
        XCTAssertEqual(item.title, "Hang out with Jenny")
        XCTAssertEqual(item.startAt, at(12, 14))
        XCTAssertEqual(item.endAt, at(12, 16))
        XCTAssertEqual(item.people, ["Jenny"])
    }

    func testIdeasSocialPutsFriendsFreeTooFirst() {
        let stretch = Ideas.Stretch(start: at(9, 14), end: at(9, 18))
        let theirs = [block(9, 8, 15)]
        let overlap = FreeTime.overlap(of: theirs, with: stretch.start, stretch.end, now: now, calendar: calendar)
        XCTAssertEqual(overlap, block(9, 15, 18))
        let sources = Ideas.Sources(items: [], friends: ["Jenny", "Hasbanny"],
                                    freeToo: [Ideas.FreeToo(name: "Jenny", block: overlap!)])
        let ideas = Ideas.ideas(for: .social, from: sources, in: stretch, now: now, calendar: calendar)
        XCTAssertEqual(ideas.first?.text, "Hang out with Jenny")
        XCTAssertEqual(ideas.first?.at, at(9, 15))
        XCTAssertTrue(ideas.first?.detail?.hasSuffix("too") == true)
        // Not also "Text Jenny"; others still get that one.
        XCTAssertFalse(ideas.contains { $0.text == "Text Jenny to hang out" })
        XCTAssertTrue(ideas.contains { $0.text == "Text Hasbanny to hang out" })
    }
}
