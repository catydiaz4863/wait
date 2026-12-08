import XCTest
@testable import Wait

/// "Get your shit together": up to 3 things that fit my time. Now = Wed Dec 9 2026, 10:00 New York.
final class PickThreeTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now
    private let hours = Slotting.day  // 9:00 – 21:30

    private func todo(_ title: String, day: Int? = nil, must: Bool = false, kind: Item.Kind = .task) -> Item {
        var item = day.map { Item.on($0, title) } ?? Item(title: title)
        item.kind = kind
        item.importance = must ? .must : .nice
        item.createdAt = now  // so "been waiting a while" doesn't depend on the real date
        return item
    }

    private func at(_ title: String, _ hour: Int, _ minute: Int = 0, day: Int = 9, kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, day, hour, minute)
        item.createdAt = now
        return item
    }

    // The usual pile: a must with no date, a call due today, an overdue return, a someday fix.
    private lazy var taxes = todo("Do taxes", must: true)  // ~60, has to happen
    private lazy var landlord = todo("Call landlord", day: 9)  // ~10, due today
    private lazy var library = todo("Return library books", day: 7)  // ~30, overdue
    private lazy var bike = todo("Fix bike")  // ~30, nice, undated
    private var pile: [Item] { [taxes, landlord, library, bike] }

    private func picks(_ items: [Item], _ time: PickThree.Time = .minutes(180), energy: PickThree.Energy = .okay,
                       skipping: Set<String> = []) -> [PickThree.Pick] {
        PickThree.picks(items, time: time, energy: energy, skipping: skipping, now: now, hours: hours, calendar: calendar)
    }

    // MARK: Time I have

    func testTimeUntilMyNextPlan() {
        let lunch = at("Lunch with Maya", 12)
        let window = PickThree.window(items: [lunch, at("Tomorrow", 9, day: 10)], now: now, hours: hours, calendar: calendar)
        XCTAssertEqual(window, PickThree.Window(minutes: 105, before: lunch))  // 2 h, minus 15 to get ready
        XCTAssertEqual(PickThree.describe(window), "About 1 h 45 min before Lunch with Maya.")
    }

    func testNoPlansMeansUpToThreeHours() {
        XCTAssertEqual(PickThree.window(items: [], now: now, hours: hours, calendar: calendar).minutes, 180)
        let late = TestClock.date(2026, 12, 9, 23)
        XCTAssertEqual(PickThree.window(items: [], now: late, hours: hours, calendar: calendar).minutes, 30)
    }

    // MARK: What counts

    func testOnlyThingsICanDoNow() {
        var done = todo("Done already")
        done.status = .done
        var waiting = todo("Hear back from Leo", kind: .loop)
        waiting.status = .waiting
        let candidates = PickThree.candidates(
            [landlord, bike, library, done, waiting, todo("Friday thing", day: 11), at("Dinner", 19),
             at("Text Maya later", 16, kind: .task), at("Missed call", 8, kind: .task), todo("Far off", day: 20)],
            now: now, calendar: calendar)
        XCTAssertEqual(Set(candidates.map(\.title)),
                       ["Call landlord", "Fix bike", "Return library books", "Missed call", "Text Maya later",
                        "Friday thing"])  // not plans, not waiting, not past next week
    }

    func testEstimatesFromTheWords() {
        XCTAssertEqual(PickThree.estimate(todo("Call landlord")), 10)
        XCTAssertEqual(PickThree.estimate(todo("Do laundry")), 60)
        XCTAssertEqual(PickThree.estimate(todo("Fix bike")), 30)
        XCTAssertEqual(PickThree.estimate(todo("Maya $20", kind: .money)), 10)
        XCTAssertEqual(PickThree.estimate(todo("Recall the order")), 10)  // whole words: "order"
        XCTAssertEqual(PickThree.estimate(todo("Recall stuff")), 30)  // not "call"
        XCTAssertEqual(PickThree.label(minutes: 60), "~1 h")
    }

    // MARK: Picking

    func testMostImportantFirstButStartWithAnEasyWin() {
        let result = picks(pile)
        XCTAssertEqual(result.map(\.item.title), ["Call landlord", "Do taxes", "Return library books"])
        XCTAssertEqual(result.map(\.reason), ["Due today", "Has to happen", "Overdue"])
        XCTAssertEqual(result.map(\.minutes), [10, 60, 30])
        XCTAssertEqual(result.first?.why, "It's due today.")
        XCTAssertEqual(PickThree.why("Fits your time"), "It fits the time you have.")
    }

    func testOnlyWhatFitsTheTime() {
        XCTAssertEqual(picks(pile, .minutes(15)).map(\.item.title), ["Call landlord"])
        // An hour: the taxes take it all; nothing else is squeezed in on top.
        XCTAssertEqual(picks(pile, .minutes(60)).map(\.item.title), ["Do taxes"])
    }

    func testLowEnergyMeansSmallThings() {
        let result = picks(pile, energy: .low)
        XCTAssertFalse(result.contains { $0.item.title == "Do taxes" })  // too big today
        XCTAssertEqual(result.first?.item.title, "Call landlord")
        XCTAssertEqual(result.first?.reason, "Quick win")
        XCTAssertEqual(result.count, 3)
    }

    func testSkippedOnesStayOut() {
        let result = picks(pile, skipping: [taxes.id])
        XCTAssertEqual(result.map(\.item.title), ["Call landlord", "Return library books", "Fix bike"])
    }

    func testAutoUsesTheTimeBeforeMyNextPlan() {
        // Plan at 10:40: 25 minutes left, so only the quick call.
        let result = picks(pile + [at("Dentist", 10, 40)], .auto)
        XCTAssertEqual(result.map(\.item.title), ["Call landlord"])
    }

    func testTodayAndOverdueBeatComingUp() {
        // A to-do wait. slotted for 4 PM today still counts as today.
        let laundryLater = at("Do laundry", 16, kind: .task)
        let friday = todo("Email the school", day: 11)
        let result = picks([friday, laundryLater, library], .minutes(180))
        XCTAssertEqual(result.map(\.item.title), ["Email the school", "Return library books", "Do laundry"])
        XCTAssertEqual(result.first { $0.item.title == "Email the school" }?.reason, "Coming up")
        XCTAssertEqual(result.first { $0.item.title == "Do laundry" }?.reason, "Due today")
        // Ranked: library (overdue) 44, laundry (today) 30, email (Fri, quick) 14; the quick one goes first.
    }

    func testEmptyWhenNothingFits() {
        XCTAssertTrue(picks([taxes], .minutes(15)).isEmpty)
        XCTAssertTrue(picks([]).isEmpty)
    }
}
