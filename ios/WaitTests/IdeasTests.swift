import XCTest
@testable import Wait

/// "✨ What should I do?" ideas, free time now, and the busy-day check. Now = Wed Dec 9 2026, 10:00.
final class IdeasTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now
    private let hours = Slotting.Window(start: 9 * 60, end: 22 * 60)

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 9) -> Date { TestClock.date(2026, 12, day, hour, minute) }

    private func plan(_ title: String, _ start: Int, _ end: Int, day: Int = 9) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = at(start, day: day)
        item.endAt = at(end, day: day)
        return item
    }

    private func todo(_ title: String, day: Int? = nil) -> Item {
        var item = Item(title: title)
        if let day {
            item.timePrecision = .day
            item.startAt = TestClock.day(day)
        }
        return item
    }

    // MARK: Busy

    func testBusyCountsTodayNotTheWholeWeek() {
        // Lots undated and later this week: not busy (this was the "Too much" bug).
        let week = (0..<8).map { todo("Later \($0)", day: 11) } + (0..<5).map { todo("Someday \($0)") }
        XCTAssertFalse(Ideas.isBusy(week, now: now, calendar: calendar))
        let today = (0..<6).map { todo("Today \($0)", day: 9) }
        XCTAssertTrue(Ideas.isBusy(today, now: now, calendar: calendar))
        // Yesterday's count as overdue.
        let mixed = (0..<3).map { todo("Today \($0)", day: 9) } + (0..<3).map { todo("Yesterday \($0)", day: 8) }
        XCTAssertTrue(Ideas.isBusy(mixed, now: now, calendar: calendar))
        // Plans don't make it busy.
        XCTAssertFalse(Ideas.isBusy((0..<6).map { plan("Plan \($0)", 11 + $0, 12 + $0, day: 10) },
                                    now: now, calendar: calendar))
    }

    // MARK: Free time now

    func testEmptyDayStartsNow() {
        let stretch = Ideas.nextStretch([], hours: hours, now: now, calendar: calendar)
        XCTAssertEqual(stretch?.start, at(10))
        XCTAssertEqual(stretch?.end, at(22))
        XCTAssertEqual(stretch.map { Ideas.title($0, calendar: calendar) }, "Free day")
    }

    func testSoonestGapThatFits() {
        // 10:00-10:20 is too short; the next gap is 11-13.
        var call = plan("Call", 10, 11)
        call.startAt = at(10, 20)
        let stretch = Ideas.nextStretch([call, plan("Class", 13, 17), plan("Dinner", 18, 22)],
                                        hours: hours, now: now, calendar: calendar)
        XCTAssertEqual(stretch?.start, at(11))
        XCTAssertEqual(stretch?.end, at(13))
    }

    func testFreeDayShowsTheButton() {
        XCTAssertTrue(Ideas.isFreeDay([], hours: hours, now: now, calendar: calendar))
        let packed = [plan("Class", 10, 12), plan("Lunch", 13, 14), plan("Gym", 16, 17), plan("Dinner", 19, 21)]
        XCTAssertFalse(Ideas.isFreeDay(packed, hours: hours, now: now, calendar: calendar), "No 3 free hours")
        let swamped = (0..<6).map { todo("Today \($0)", day: 9) }
        XCTAssertFalse(Ideas.isFreeDay(swamped, hours: hours, now: now, calendar: calendar), "Too much to do")
    }

    func testBusyDayStillGetsIdeas() {
        // Lots of to-dos doesn't hide the button's ideas any more: I asked.
        let today = (0..<6).map { todo("Today \($0)", day: 9) }
        XCTAssertNotNil(Ideas.nextStretch(today, hours: hours, now: now, calendar: calendar))
    }

    func testWorkLeavesNoTime() {
        let shift = plan("Work", 10, 22)
        XCTAssertNil(Ideas.nextStretch([], busy: [shift], hours: hours, now: now, calendar: calendar))
    }

    func testMattersOneAtATime() {
        var pay = Item(title: "Pay Priya back")
        pay.kind = .money
        var essay = Item(title: "Essay")
        essay.importance = .must
        essay.dueAt = at(17, day: 13)
        let items = [pay, essay]
        let first = Ideas.matters(items, shown: [], now: now, hours: hours, calendar: calendar)
        XCTAssertNotNil(first)
        let second = Ideas.matters(items, shown: [first!.item.id], now: now, hours: hours, calendar: calendar)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first?.item.id, second?.item.id, "Another one shows a different one")
        XCTAssertNil(Ideas.matters(items, shown: [pay.id, essay.id], now: now, hours: hours, calendar: calendar),
                     "Then it says that's all")
    }

    // MARK: One that matters

    func testOneThatMatters() {
        var essay = todo("Essay")
        essay.importance = .must
        essay.dueAt = at(23, 59, day: 11)
        var far = todo("Taxes")
        far.importance = .must
        far.dueAt = at(12, day: 30)
        var small = todo("Plants")
        small.dueAt = at(12, day: 10)
        XCTAssertEqual(Ideas.oneThatMatters([far, small, essay], now: now, calendar: calendar)?.title, "Essay")
        XCTAssertNil(Ideas.oneThatMatters([essay], skipping: [essay.id], now: now, calendar: calendar))
    }

    // MARK: Ideas

    private var freeAfternoon: Ideas.Stretch { Ideas.Stretch(start: at(13), end: at(18)) }

    func testChoresFromGroceriesAndLaterThisWeek() {
        let list = ItemList(name: "Groceries", kind: .shopping)
        let eggs = ListEntry(listId: list.id, text: "Eggs")
        let laundry = todo("Laundry", day: 11)
        let sources = Ideas.Sources(items: [plan("Class", 10, 13), laundry], lists: [list], entries: [eggs])
        let ideas = Ideas.ideas(for: .chores, from: sources, in: freeAfternoon, now: now, calendar: calendar)
        XCTAssertEqual(ideas.map(\.text), ["Go grocery shopping", "Laundry"])
        XCTAssertEqual(ideas.first?.at, at(13))
        XCTAssertEqual(ideas.last?.detail, "Moves from Friday")
        XCTAssertEqual(ideas.last.map(Ideas.apply)?.startAt, at(13))
        XCTAssertEqual(ideas.last.map(Ideas.apply)?.id, laundry.id)
    }

    func testAlreadyPlannedIsSkipped() {
        let groceries = ItemList(name: "Groceries", kind: .shopping)
        let watch = ItemList(name: "Movies to watch", kind: .ideas)
        let entries = [ListEntry(listId: groceries.id, text: "Eggs"),
                       ListEntry(listId: watch.id, text: "Avengers"),
                       ListEntry(listId: watch.id, text: "Dune")]
        let items = [plan("Avengers with Angel", 19, 22, day: 11), todo("Grocery run", day: 12)]
        let sources = Ideas.Sources(items: items, lists: [groceries, watch], entries: entries)
        XCTAssertTrue(Ideas.ideas(for: .chores, from: sources, in: freeAfternoon, now: now, calendar: calendar)
            .allSatisfy { $0.text != "Go grocery shopping" })
        XCTAssertEqual(Ideas.ideas(for: .meTime, from: sources, in: freeAfternoon, now: now, calendar: calendar)
            .map(\.text), ["Watch Dune"])
    }

    func testSetTimesSharedAndPeopleStayPut() {
        var locked = todo("Dentist", day: 11)
        locked.firmness = .locked
        var withSam = todo("Help Sam move", day: 11)
        withSam.people = ["Sam"]
        let shared = todo("Spring cleaning", day: 12)
        let mine = todo("Spring cleaning closet", day: 12)
        let sources = Ideas.Sources(items: [locked, withSam, shared, mine], shared: [shared.id])
        XCTAssertEqual(Ideas.ideas(for: .chores, from: sources, in: freeAfternoon, now: now, calendar: calendar)
            .map(\.text), ["Spring cleaning closet"])
    }

    func testSocialFromPlacesAndFriends() {
        let places = ItemList(name: "Restaurants to try", kind: .places)
        var been = ListEntry(listId: places.id, text: "Old spot")
        been.isDone = true
        let sources = Ideas.Sources(items: [plan("Dinner with Jenny", 19, 21, day: 12)], lists: [places],
                                    entries: [been, ListEntry(listId: places.id, text: "Taco Place")],
                                    friends: ["Jenny", "Hasbanny"])
        XCTAssertEqual(Ideas.ideas(for: .social, from: sources, in: freeAfternoon, now: now, calendar: calendar)
            .map(\.text), ["Try Taco Place", "Text Hasbanny to hang out"])
    }

    func testMeTimeHabitsThenRest() {
        var gym = Habit(name: "Gym", emoji: "🏋️")
        gym.usualStart = 17 * 60
        gym.usualEnd = 18 * 60
        let sources = Ideas.Sources(items: [], habits: [gym], habitsToDo: [gym.id])
        let ideas = Ideas.ideas(for: .meTime, from: sources, in: freeAfternoon, now: now, calendar: calendar)
        XCTAssertEqual(ideas.map(\.text), ["🏋️ Gym"])
        XCTAssertEqual(ideas.first?.minutes, 60)
        XCTAssertEqual(Ideas.ideas(for: .meTime, from: Ideas.Sources(items: []), in: freeAfternoon,
                                   now: now, calendar: calendar).map(\.id), ["rest"])
    }

    func testIdeasGoAroundPlans() {
        let list = ItemList(name: "Target", kind: .shopping)
        let sources = Ideas.Sources(items: [plan("Call", 13, 14)], lists: [list],
                                    entries: [ListEntry(listId: list.id, text: "Shampoo")])
        let idea = Ideas.ideas(for: .chores, from: sources, in: freeAfternoon, now: now, calendar: calendar).first
        XCTAssertEqual(idea?.text, "Shopping: Target")
        XCTAssertEqual(idea?.at, at(14))
    }

    // MARK: Get ahead

    func testGetAheadFromSchoolAndWork() {
        var lab = todo("Lab report")
        lab.area = .school
        lab.dueAt = at(23, 59, day: 14)
        var session = todo("Work on: Essay", day: 11)
        session.area = .school
        var essay = todo("Essay")
        essay.area = .school
        essay.dueAt = at(23, 59, day: 15)
        session.sessionFor = essay.id
        var deck = todo("Update the deck")
        deck.area = .work
        let laundry = todo("Laundry")
        let sources = Ideas.Sources(items: [lab, session, essay, deck, laundry])
        let ideas = Ideas.ideas(for: .getAhead, from: sources, in: freeAfternoon, now: now, calendar: calendar)
        XCTAssertEqual(ideas.map(\.text), ["Work on: Essay", "Work on: Lab report", "Update the deck"])
        XCTAssertTrue(ideas.first?.detail?.hasPrefix("Moves from Friday · Due") == true)
        let started = ideas[1]
        XCTAssertEqual(Ideas.apply(started).sessionFor, lab.id)
        XCTAssertEqual(Ideas.apply(started).area, .school)
        // Chores never pulls school or work.
        XCTAssertEqual(Ideas.ideas(for: .chores, from: sources, in: freeAfternoon, now: now, calendar: calendar)
            .map(\.text), ["Laundry"])
        // The one already up top isn't repeated.
        var featured = sources
        featured.featured = lab.id
        XCTAssertFalse(Ideas.ideas(for: .getAhead, from: featured, in: freeAfternoon, now: now, calendar: calendar)
            .contains { $0.text == "Work on: Lab report" })
    }

    // MARK: Mood

    func testMoodOrderLearns() {
        XCTAssertEqual(Ideas.order([:]), [.social, .chores, .meTime])
        XCTAssertEqual(Ideas.order(["meTime": 3, "chores": 1]), [.meTime, .chores, .social])
        XCTAssertEqual(Ideas.order([:], getAhead: true), [.social, .chores, .meTime, .getAhead])
        XCTAssertEqual(Ideas.order(["getAhead": 2], getAhead: false), [.social, .chores, .meTime])
        let defaults = UserDefaults(suiteName: "IdeasTests")!
        defaults.removePersistentDomain(forName: "IdeasTests")
        Ideas.picked(.chores, defaults)
        Ideas.picked(.chores, defaults)
        XCTAssertEqual(Ideas.order(Ideas.counts(defaults)).first, .chores)
    }
}
