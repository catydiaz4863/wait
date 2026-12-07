import XCTest
import GRDB
@testable import Wait

/// Due dates, areas and work sessions. Now is Wed Dec 9 2026, 10:00.
final class DeadlinesTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func deadline(_ title: String = "Pharm homework", due: Date, area: Item.Area? = .school) -> Item {
        var item = Item(title: title)
        item.importance = .must
        item.dueAt = due
        item.area = area
        return item
    }

    private var sundayMidnight: Date { TestClock.date(2026, 12, 13, 23, 59) }

    // MARK: - Booking sessions

    func testSessionsSpreadOutBeforeTheDueDay() {
        let homework = deadline(due: sundayMidnight)
        let sessions = Deadlines.sessions(for: homework, count: 2, among: [], now: now, calendar: calendar)

        // Wed–Sat are free; two sessions go every other day, ending Saturday.
        XCTAssertEqual(sessions.map { calendar.startOfDay(for: $0.startAt!) }, [TestClock.day(10), TestClock.day(12)])
        XCTAssertTrue(sessions.allSatisfy { $0.title == "Work on: Pharm homework" })
        XCTAssertTrue(sessions.allSatisfy { $0.sessionFor == homework.id && $0.area == .school })
        XCTAssertTrue(sessions.allSatisfy { $0.timePrecision == .exact && $0.importance == .must })
        XCTAssertEqual(sessions[0].endAt?.timeIntervalSince(sessions[0].startAt!), 60 * 60)
    }

    func testNeverTheDueNightWhenThereAreOtherDays() {
        let homework = deadline(due: sundayMidnight)
        let sessions = Deadlines.sessions(for: homework, count: 4, among: [], now: now, calendar: calendar)
        XCTAssertEqual(sessions.count, 4)
        XCTAssertFalse(sessions.contains { calendar.isDate($0.startAt!, inSameDayAs: sundayMidnight) })
    }

    func testDueTodayFitsBeforeTheDeadline() {
        let quiz = deadline("Quiz", due: TestClock.date(2026, 12, 9, 15))
        let sessions = Deadlines.sessions(for: quiz, count: 2, minutes: 90, among: [], now: now, calendar: calendar)
        XCTAssertFalse(sessions.isEmpty)
        XCTAssertTrue(sessions.allSatisfy { $0.endAt! <= quiz.dueAt! && $0.startAt! > now })
    }

    func testSessionsGoAroundBusyTimes() {
        var shift = Item(title: "Clinicals")
        shift.kind = .plan
        shift.timePrecision = .exact
        shift.startAt = TestClock.date(2026, 12, 12, 7)
        shift.endAt = TestClock.date(2026, 12, 12, 15)
        let homework = deadline(due: sundayMidnight)

        let sessions = Deadlines.sessions(for: homework, count: 1, among: [shift], now: now, calendar: calendar)
        XCTAssertEqual(sessions.first?.startAt, TestClock.date(2026, 12, 12, 15))
    }

    func testNothingForAPastDeadlineOrZeroSessions() {
        XCTAssertTrue(Deadlines.sessions(for: deadline(due: TestClock.date(2026, 12, 8)), count: 2, among: [],
                                         now: now, calendar: calendar).isEmpty)
        XCTAssertTrue(Deadlines.sessions(for: deadline(due: sundayMidnight), count: 0, among: [],
                                         now: now, calendar: calendar).isEmpty)
    }

    // MARK: - Words

    func testLabelsAndCountdown() {
        XCTAssertTrue(Deadlines.label(sundayMidnight, now: now, calendar: calendar).hasPrefix("Due Sun"))
        XCTAssertTrue(Deadlines.label(TestClock.date(2026, 12, 9, 17), now: now, calendar: calendar).hasPrefix("Due today"))
        XCTAssertTrue(Deadlines.label(TestClock.date(2026, 12, 8, 17), now: now, calendar: calendar).hasPrefix("Was due"))
        XCTAssertEqual(Deadlines.countdown(to: TestClock.date(2026, 12, 9, 13), now: now, calendar: calendar), "in 3 hours")
        XCTAssertEqual(Deadlines.countdown(to: sundayMidnight, now: now, calendar: calendar), "in 4 days")
        XCTAssertEqual(Deadlines.countdown(to: TestClock.date(2026, 12, 8, 9), now: now, calendar: calendar), "1 day late")
    }

    // MARK: - Where it shows up

    func testUndatedDeadlinesGoToDueSoonOrToday() {
        let later = deadline("Care plan", due: sundayMidnight)
        let tonight = deadline("Discussion post", due: TestClock.date(2026, 12, 9, 23, 59))
        let agenda = Agenda.build(from: [later, tonight], now: now, calendar: calendar)
        XCTAssertEqual(agenda.due.map(\.title), ["Care plan"])
        XCTAssertEqual(agenda.today.map(\.title), ["Discussion post"])
        XCTAssertTrue(agenda.anytime.isEmpty)
    }

    func testDeadlinesDontGetASlotOfTheirOwn() {
        XCTAssertFalse(Slotting.needsTime(deadline(due: sundayMidnight)))
    }

    // MARK: - From the chat

    func testCaptureMapsDueAreaAndBooksSessions() {
        var captured = CapturedItem(
            title: "Pharm: Ch. 12 quiz", kind: "task", importance: "must", firmness: "flexible", precision: "none",
            date: "", time: "", endDate: "", endTime: "", partOfDay: "", waitingOn: "", note: "")
        captured.dueDate = "2026-12-13"
        captured.area = "school"
        captured.sessions = 2
        captured.minutes = 90
        let plan = CaptureService.Plan(actions: [CaptureAction(type: .create, item: captured)], summary: "", question: "")

        let result = CaptureMapper.result(of: plan, context: [:], schedule: [], now: now, calendar: calendar)

        let quiz = result.created.first { $0.sessionFor == nil }
        XCTAssertEqual(quiz?.dueAt, sundayMidnight)  // no time = end of that day
        XCTAssertEqual(quiz?.area, .school)
        XCTAssertNil(quiz?.startAt)
        XCTAssertTrue(result.pickedTimes.isEmpty)
        let sessions = result.created.filter { $0.sessionFor == quiz?.id }
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions.first?.endAt?.timeIntervalSince(sessions.first!.startAt!), 90 * 60)
        XCTAssertEqual(Deadlines.booked(in: result.created).first?.sessions.count, 2)
    }

    func testPersonalIsTheDefaultAndRoundTrips() {
        XCTAssertNil(CaptureMapper.area("personal"))
        XCTAssertNil(CaptureMapper.area(""))
        XCTAssertEqual(CaptureMapper.area("work"), .work)

        let homework = deadline(due: TestClock.date(2026, 12, 13, 17, 30))
        let back = CaptureMapper.captured(from: homework, calendar: calendar)
        XCTAssertEqual(back.dueDate, "2026-12-13")
        XCTAssertEqual(back.dueTime, "17:30")
        XCTAssertEqual(back.area, "school")
        XCTAssertEqual(CaptureMapper.captured(from: Item(title: "Gym"), calendar: calendar).area, "personal")
    }

    // MARK: - Store

    func testFinishingADeadlineDropsItsOpenSessions() throws {
        let database = try AppDatabase.empty()
        let store = ItemStore(database: database, calendar: calendar)
        let homework = deadline(due: TestClock.date(2026, 12, 20, 23, 59))
        store.add(homework)
        let booked = store.planSessions(for: homework, count: 3, now: now, calendar: calendar)
        XCTAssertEqual(booked.count, 3)
        XCTAssertEqual(store.sessions(for: homework).count, 3)

        // Did one, then turned it in.
        store.complete(store.items.first { $0.id == booked[0].id }!)
        store.complete(store.items.first { $0.id == homework.id }!)

        let sessions = store.items.filter { $0.sessionFor == homework.id }
        XCTAssertEqual(sessions.filter { $0.status == .done }.count, 1)
        XCTAssertEqual(sessions.filter { $0.status == .dropped }.count, 2)
        XCTAssertEqual(Deadlines.progress(of: homework, among: store.items).done, 1)
    }

    func testPlanningAgainReplacesSessionsStillAhead() throws {
        let database = try AppDatabase.empty()
        let store = ItemStore(database: database, calendar: calendar)
        let homework = deadline(due: TestClock.date(2026, 12, 20, 23, 59))
        store.add(homework)
        store.planSessions(for: homework, count: 3, now: now, calendar: calendar)
        store.planSessions(for: homework, count: 2, now: now, calendar: calendar)
        XCTAssertEqual(store.sessions(for: homework).filter { $0.deletedAt == nil }.count, 2)
    }

    func testDueAndAreaSurviveTheDatabase() throws {
        let database = try AppDatabase.empty()
        let store = ItemStore(database: database, calendar: calendar)
        store.add(deadline(due: sundayMidnight, area: .work))
        let reloaded = ItemStore(database: database, calendar: calendar)
        XCTAssertEqual(reloaded.items.first?.dueAt, sundayMidnight)
        XCTAssertEqual(reloaded.items.first?.area, .work)
    }
}

final class AreaFilterTests: XCTestCase {
    func testFilterByArea() {
        var pharm = Item(title: "Pharm")
        pharm.area = .school
        var report = Item(title: "Report")
        report.area = .work
        let gym = Item(title: "Gym")
        let items = [pharm, report, gym]

        XCTAssertTrue(AreaFilter.offered(items))
        XCTAssertFalse(AreaFilter.offered([gym]))
        XCTAssertEqual(AreaFilter.apply(items, "").count, 3)
        XCTAssertEqual(AreaFilter.apply(items, "school").map(\.title), ["Pharm"])
        XCTAssertEqual(AreaFilter.apply(items, "personal").map(\.title), ["Gym"])
    }
}

final class DeadlineNotificationTests: XCTestCase {
    func testEveningBeforeAndMorningOf() {
        var essay = Item(title: "Care plan")
        essay.importance = .must
        essay.dueAt = TestClock.date(2026, 12, 13, 23, 59)
        let notes = NotificationPlanner.plan(items: [essay], now: TestClock.now, calendar: TestClock.calendar)
            .filter { $0.itemID == essay.id }
        XCTAssertEqual(notes.map(\.fireDate), [TestClock.date(2026, 12, 12, 19), TestClock.date(2026, 12, 13, 9)])
        XCTAssertTrue(notes[0].body.hasPrefix("Due tomorrow"))
    }

    func testAFutureDeadlineIsNotResurfaced() {
        var essay = Item(title: "Care plan")
        essay.importance = .must
        essay.dueAt = TestClock.date(2026, 12, 13, 23, 59)
        XCTAssertEqual(Resurfacing.track(for: essay, now: TestClock.now, calendar: TestClock.calendar), .none)
    }
}
