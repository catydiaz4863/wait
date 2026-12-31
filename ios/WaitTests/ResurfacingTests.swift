import XCTest
@testable import Wait

final class ResurfacingTests: XCTestCase {
    private let calendar = TestClock.calendar

    /// 12:30 on a December day: the resurfacing time.
    private func slot(_ day: Int, month: Int = 12, year: Int = 2026) -> Date {
        TestClock.date(year, month, day, 12, 30)
    }

    private func maintain(_ item: Item, now: Date = TestClock.now) -> Item {
        Resurfacing.maintain(item, now: now, calendar: calendar)?.item ?? item
    }

    private func undated(_ title: String, createdDay: Int) -> Item {
        var item = Item(title: title)
        item.createdAt = TestClock.date(2026, 12, createdDay, 9)
        return item
    }

    // MARK: - Nice-to-haves

    func testNewNiceToHaveComesBackAfterAWeek() {
        let clothes = undated("Buy clothes", createdDay: 5)
        XCTAssertEqual(maintain(clothes).nextCheckAt, slot(12))
    }

    func testOldNiceToHaveGetsTheNextLunchtime() {
        // Created Dec 1: its one-week mark (Dec 8) already passed, so: today 12:30.
        let clothes = undated("Buy clothes", createdDay: 1)
        XCTAssertEqual(maintain(clothes).nextCheckAt, slot(9))
    }

    func testMissedDatedThingsStayOnTheirDayQuietly() {
        let mall = Item.on(7, "Go to the mall")
        let maintained = maintain(mall)

        XCTAssertEqual(maintained.startAt, TestClock.day(7))  // still on its day
        XCTAssertNil(maintained.nextCheckAt)                  // and never asked about
        XCTAssertEqual(maintained.status, .open)              // not done, not dropped
    }

    func testUnansweredAsksSpaceOutThenAFinalAsk() {
        var clothes = undated("Buy clothes", createdDay: 1)
        clothes.nextCheckAt = slot(8)  // ask #1 went by unanswered

        let afterFirst = maintain(clothes)
        XCTAssertEqual(afterFirst.resurfaceCount, 1)
        XCTAssertEqual(afterFirst.nextCheckAt, slot(22))  // + 2 weeks

        let afterSecond = maintain(afterFirst, now: TestClock.date(2026, 12, 23, 10))
        XCTAssertEqual(afterSecond.resurfaceCount, 2)  // next one is the final ask
        XCTAssertEqual(afterSecond.nextCheckAt, slot(5, month: 1, year: 2027))
    }

    func testUnansweredFinalAskDropsQuietlyAfterGrace() {
        var closet = undated("Clean closet", createdDay: 1)
        closet.resurfaceCount = ResurfaceRules.standard.lastNiceAsk
        closet.nextCheckAt = slot(8)

        // Dec 9: still within the 2-day grace.
        XCTAssertNil(Resurfacing.maintain(closet, now: TestClock.now, calendar: calendar))

        // Dec 11: grace over.
        let change = Resurfacing.maintain(closet, now: TestClock.date(2026, 12, 11, 9), calendar: calendar)
        XCTAssertEqual(change?.item.status, .dropped)
        XCTAssertEqual(change?.event, .dropped)
    }

    func testNotNowAndKeep() {
        var clothes = undated("Buy clothes", createdDay: 1)
        clothes.nextCheckAt = slot(9)

        let notNow = Resurfacing.notNow(clothes, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(notNow.resurfaceCount, 1)
        XCTAssertEqual(notNow.nextCheckAt, slot(23))

        var atFinal = clothes
        atFinal.resurfaceCount = ResurfaceRules.standard.lastNiceAsk
        let kept = Resurfacing.keep(atFinal, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(kept.resurfaceCount, 0)
        XCTAssertEqual(kept.nextCheckAt, slot(6, month: 1, year: 2027))  // + 4 weeks
    }

    // MARK: - Musts, waiting, money

    func testWaitingOnSomeoneEveryThreeDays() {
        var photoshoot = undated("Photoshoot date", createdDay: 8)
        photoshoot.kind = .loop
        photoshoot.status = .waiting

        let first = maintain(photoshoot)
        XCTAssertEqual(first.nextCheckAt, slot(11))

        let later = maintain(first, now: TestClock.date(2026, 12, 12, 9))
        XCTAssertEqual(later.nextCheckAt, slot(14))
    }

    func testMoneyWeekly() {
        var money = undated("Pay Priya back $40", createdDay: 8)
        money.kind = .money
        XCTAssertEqual(maintain(money).nextCheckAt, slot(15))
    }

    func testOverdueMustDoesntNag() {
        var rent = Item.on(5, "Pay rent")
        rent.importance = .must

        let maintained = maintain(rent)
        XCTAssertNil(maintained.nextCheckAt)
        XCTAssertEqual(maintained.startAt, TestClock.day(5))  // keeps its date
    }

    func testAMustDaysAgoIsMarkedDidntHappen() {
        // Dec 5 is 4 days ago, past the 3 days Missed shows a must: it didn't happen (H2).
        var doctor = Item.on(5, "Doctor")
        doctor.importance = .must
        let change = Resurfacing.maintain(doctor, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(change?.item.status, .dropped)
        XCTAssertEqual(change?.event, .dropped)
        XCTAssertEqual(change?.item.startAt, TestClock.day(5))  // still on its day

        var recent = Item.on(7, "Dentist")
        recent.importance = .must
        XCTAssertEqual(maintain(recent).status, .open)  // still shown in Missed: waits
    }

    func testARepeatingMustMovesOnOnceItsLetGo() {
        var rent = Item.on(5, "Pay rent")
        rent.importance = .must
        rent.repeatRule = RepeatRule(unit: .month)
        // Dec 5 is 4 days ago: past the 3 days Missed shows a must, so the next one comes.
        XCTAssertEqual(maintain(rent).startAt, TestClock.date(2027, 1, 5))

        var recent = Item.on(7, "Pay phone bill")
        recent.importance = .must
        recent.repeatRule = RepeatRule(unit: .month)
        XCTAssertEqual(maintain(recent).startAt, TestClock.day(7))  // still shown: waits
    }

    // MARK: - Housekeeping

    func testUpcomingDatedItemsDontResurface() {
        var lunch = Item.on(12, "Lunch")
        lunch.nextCheckAt = slot(10)
        lunch.resurfaceCount = 1

        let maintained = maintain(lunch)
        XCTAssertNil(maintained.nextCheckAt)
        XCTAssertEqual(maintained.resurfaceCount, 0)
    }

    func testMaintenanceIsIdempotent() {
        let items = [
            undated("Buy clothes", createdDay: 1),
            Item.on(7, "Go to the mall"),
            Item.on(12, "Lunch"),
        ]
        let once = Resurfacing.maintain(items: items, now: TestClock.now, calendar: calendar)
        let applied = items.map { item in once.first { $0.item.id == item.id }?.item ?? item }
        let twice = Resurfacing.maintain(items: applied, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(once.count, 1)  // only the undated one gets an ask
        XCTAssertTrue(twice.isEmpty)
    }
}
