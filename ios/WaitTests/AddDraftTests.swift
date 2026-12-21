import XCTest
@testable import Wait

/// The simple Add form and occasions (mocks 37.2–37.8).
final class AddDraftTests: XCTestCase {
    private let cal = TestClock.calendar
    private let now = TestClock.now  // Wed, Dec 9 2026, 10:00

    private func draft(on day: Date? = nil, at time: Date? = nil, minutes: Int? = nil) -> AddDraft {
        AddDraft(now: now, calendar: cal, on: day, at: time, minutes: minutes)
    }

    // MARK: - Starting

    func testFromHomeStartsToday() {
        let d = draft()
        XCTAssertEqual(d.dayPick, .today)
        XCTAssertEqual(d.suggestedDay, TestClock.day(12))  // the coming Saturday
        XCTAssertEqual(d.timePick, .anyTime)
        XCTAssertEqual(d.whenText(now: now, calendar: cal), "Today")
    }

    func testFromTheCalendarStartsOnThatDay() {
        let d = draft(on: TestClock.day(19))
        XCTAssertEqual(d.dayPick, .suggested)
        XCTAssertEqual(d.suggestedDay, TestClock.day(19))
        XCTAssertEqual(draft(on: TestClock.day(10)).dayPick, .tomorrow)
    }

    func testFromATappedTime() {
        let d = draft(at: TestClock.date(2026, 12, 19, 19), minutes: 120)
        XCTAssertEqual(d.timePick, .exact)
        XCTAssertEqual(d.whenText(now: now, calendar: cal), "Sat, Dec 19 · 7 – 9 PM")
        let item = d.item(now: now, calendar: cal)
        XCTAssertEqual(item.kind, .plan)
        XCTAssertEqual(item.timePrecision, .exact)
        XCTAssertEqual(item.startAt, TestClock.date(2026, 12, 19, 19))
        XCTAssertEqual(item.endAt, TestClock.date(2026, 12, 19, 21))
    }

    // MARK: - Events

    func testEventPartOfDayAndPlace() {
        var d = draft()
        d.title = "  Movies with Jenny "
        d.dayPick = .suggested
        d.timePick = .part(.evening)
        d.place = " AMC "
        d.must = true
        let item = d.item(now: now, calendar: cal)
        XCTAssertEqual(item.title, "Movies with Jenny")
        XCTAssertEqual(item.startAt, TestClock.day(12))
        XCTAssertEqual(item.timePrecision, .partOfDay)
        XCTAssertEqual(item.partOfDay, .evening)
        XCTAssertEqual(item.location, "AMC")
        XCTAssertEqual(item.importance, .must)
    }

    func testEndBeforeStartRunsPastMidnight() {
        var d = draft(at: TestClock.date(2026, 12, 19, 22))
        d.end = TestClock.date(2026, 12, 19, 1)
        let item = d.item(now: now, calendar: cal)
        XCTAssertEqual(item.endAt, TestClock.date(2026, 12, 20, 1))
    }

    func testExtras() {
        var d = draft()
        d.title = "Gym"
        d.repeatPick = .weekdays
        d.remindPick = .hourBefore
        d.note = "  bring a towel "
        let item = d.item(now: now, calendar: cal)
        XCTAssertEqual(item.repeatRule, RepeatRule(unit: .week, weekdays: [2, 3, 4, 5, 6]))
        XCTAssertEqual(item.reminders, ReminderChoice(nightBefore: false, minutesBefore: [60]))
        XCTAssertEqual(item.note, "bring a towel")
        XCTAssertFalse(d.canInvite)  // repeating things can't be shared
        d.note = "   "
        XCTAssertNil(d.item(now: now, calendar: cal).note)
    }

    // MARK: - To-dos (37.7)

    func testTodoWhens() {
        var d = draft()
        d.title = "Call the landlord"
        d.kind = .todo
        XCTAssertEqual(d.item(now: now, calendar: cal).kind, .task)
        XCTAssertEqual(d.item(now: now, calendar: cal).timePrecision, .day)

        d.dayPick = .someday
        XCTAssertEqual(d.item(now: now, calendar: cal).timePrecision, .none)
        XCTAssertNil(d.item(now: now, calendar: cal).startAt)
        XCTAssertEqual(d.whenText(now: now, calendar: cal), "No date")

        d.dayPick = .thisWeek
        let week = d.item(now: now, calendar: cal)
        XCTAssertEqual(week.timePrecision, .range)
        XCTAssertEqual(week.startAt, TestClock.day(9))
        XCTAssertEqual(week.endAt, TestClock.day(13))  // Sunday

        d.dayPick = .tomorrow
        d.timePick = .dueBy
        d.start = TestClock.date(2026, 12, 9, 17)
        let due = d.item(now: now, calendar: cal)
        XCTAssertNil(due.startAt)
        XCTAssertEqual(due.dueAt, TestClock.date(2026, 12, 10, 17))
        XCTAssertEqual(d.whenText(now: now, calendar: cal), "Due tomorrow by 5 PM")

        d.timePick = .exact
        let timed = d.item(now: now, calendar: cal)
        XCTAssertEqual(timed.startAt, TestClock.date(2026, 12, 10, 17))
        XCTAssertNil(timed.endAt)  // to-dos have no end
    }

    func testToDoStartsWithNoDateUnlessOpenedOnADay() {
        var d = draft()
        d.kind = .todo
        d.becameTodo()
        XCTAssertEqual(d.dayPick, .someday)
        XCTAssertNil(d.item(now: now, calendar: cal).startAt)  // To-dos › Anytime, not 9 AM today

        var onDay = draft(on: TestClock.day(12))
        onDay.kind = .todo
        onDay.becameTodo()
        XCTAssertEqual(onDay.dayPick, .suggested)  // from the Calendar: that day stays

        var picked = draft()
        picked.dayChosen = true
        picked.kind = .todo
        picked.becameTodo()
        XCTAssertEqual(picked.dayPick, .today)  // I picked Today myself

        var find = draft()
        find.kind = .todo
        find.timePick = .findTime
        XCTAssertEqual(find.item(now: now, calendar: cal).timePrecision, .day)  // the time is found on save
    }

    func testRepeatWithoutADayStartsToday() {
        var d = draft()
        d.kind = .todo
        d.dayPick = .someday
        d.repeatPick = .daily
        let item = d.item(now: now, calendar: cal)
        XCTAssertEqual(item.startAt, TestClock.day(9))
        XCTAssertEqual(item.timePrecision, .day)
    }

    // MARK: - Make this an occasion? (37.5)

    func testBigWords() {
        XCTAssertEqual(AddDraft.bigWord(in: "Posada 🎄"), "posada")
        XCTAssertEqual(AddDraft.bigWord(in: "Maya's birthday party"), "birthday")
        XCTAssertEqual(AddDraft.bigWord(in: "Baby shower!"), "baby shower")
        XCTAssertNil(AddDraft.bigWord(in: "Department meeting"))
        XCTAssertNil(AddDraft.bigWord(in: "Movies with Jenny"))
    }

    func testWhenToAsk() {
        var d = draft()
        d.title = "Movies with Jenny"
        d.invite = ["a:jenny"]
        XCTAssertNil(d.occasionWhy)

        d.invite = ["a", "b", "c", "d"]
        XCTAssertEqual(d.occasionWhy, "4 people! Get the fun page, a link for anyone, and who’s going.")
        d.title = "Posada"
        XCTAssertEqual(d.occasionWhy, "4 people and a posada! Get the fun page, a link for anyone, and who’s going.")
        d.invite = []
        XCTAssertEqual(d.occasionWhy, "A posada! Get the fun page, a link for anyone, and who’s going.")

        d.title = "Dinner"
        d.invite = ["a", "b"]
        d.usedCircle = true
        XCTAssertNotNil(d.occasionWhy)  // a circle of 2 counts

        d.noOccasion = true
        XCTAssertNil(d.occasionWhy)  // No thanks: not asked again
        d.noOccasion = false
        d.kind = .todo
        XCTAssertNil(d.occasionWhy)
    }

    func testALinkNeedsAnOccasion() {
        var d = draft()
        d.title = "Dinner"
        d.link = true
        XCTAssertEqual(d.occasionWhy, "A link lets anyone answer, even without wait. Links come with occasions.")
    }

    // MARK: - As an occasion (37.6)

    func testEmojiFromTheName() {
        XCTAssertEqual(AddDraft.splitEmoji("Posada 🎄").title, "Posada")
        XCTAssertEqual(AddDraft.splitEmoji("Posada 🎄").emoji, "🎄")
        XCTAssertEqual(AddDraft.splitEmoji("Ski trip").emoji, "🧳")
        XCTAssertEqual(AddDraft.splitEmoji("Team 2").title, "Team 2")  // digits aren't emoji
        XCTAssertEqual(AddDraft.splitEmoji("Hangout").emoji, "🎉")
    }

    func testOccasionWithTheDaySet() throws {
        var d = draft(at: TestClock.date(2026, 12, 19, 19))
        d.title = "Posada 🎄"
        d.place = "Marlowe’s"
        d.invite = ["a:maya", "a:ana"]
        let occasion = d.occasion(now: now, calendar: cal)
        XCTAssertTrue(occasion.dayIsSet)
        XCTAssertTrue(occasion.isReady)
        XCTAssertEqual(occasion.title, "Posada")
        XCTAssertEqual(occasion.emoji, "🎄")
        XCTAssertEqual(occasion.invite, ["a:maya", "a:ana"])

        let wire = occasion.wire(now: now, timeZone: cal.timeZone)
        XCTAssertEqual(wire.mode, "rsvp")
        XCTAssertTrue(wire.questions.isEmpty)
        let fixed = try XCTUnwrap(wire.fixed)
        XCTAssertEqual(fixed["day"], SharedPlan.Option(label: "Sat, Dec 19", value: "2026-12-19"))
        XCTAssertEqual(fixed["time"], SharedPlan.Option(label: "7 PM", value: "19:00"))
        XCTAssertEqual(fixed["place"], SharedPlan.Option(label: "Marlowe’s"))
    }

    func testAllDayOccasionHasNoTime() throws {
        var d = draft(on: TestClock.day(19))
        d.title = "Camping"
        let wire = d.occasion(now: now, calendar: cal).wire(now: now, timeZone: cal.timeZone)
        XCTAssertNil(try XCTUnwrap(wire.fixed)["time"])
        XCTAssertNil(wire.fixed?["place"])
    }

    func testVotingOccasionIsUnchanged() {
        var vote = SharedPlanDraft.starter
        vote.dayIsSet = false
        vote.title = "Posada"
        let wire = vote.wire(now: now, timeZone: cal.timeZone)
        XCTAssertNil(wire.fixed)
        XCTAssertEqual(wire.questions.count, 2)
        XCTAssertFalse(vote.isReady)  // the questions still need options
    }

    // MARK: - Words

    func testTimeWords() {
        XCTAssertEqual(AddDraft.timeLabel(TestClock.date(2026, 12, 9, 19, 30), calendar: cal), "7:30 PM")
        XCTAssertEqual(AddDraft.timeLabel(TestClock.date(2026, 12, 9, 0), calendar: cal), "12 AM")
        XCTAssertEqual(AddDraft.spanLabel(TestClock.date(2026, 12, 9, 11), TestClock.date(2026, 12, 9, 13), calendar: cal),
                       "11 AM – 1 PM")
        XCTAssertEqual(AddDraft.chipLabel(TestClock.day(19), calendar: cal), "Sat 19")
    }
}
