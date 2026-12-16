import XCTest
@testable import Wait

/// Which reminders things get by planning style, my own picks, "keep reminding me",
/// and tomorrow in the evening check-in.
final class RemindersTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func rules(_ planning: SetupAnswers.Planning) -> NotificationRules {
        var rules = NotificationRules()
        rules.planning = planning
        return rules
    }

    private func plan(_ items: [Item], _ planning: SetupAnswers.Planning = .inBetween,
                      answered: [String: Date] = [:]) -> [PlannedNotification] {
        NotificationPlanner.plan(items: items, now: TestClock.now, rules: rules(planning), calendar: calendar,
                                 answered: answered)
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { TestClock.date(2026, 12, day, hour, minute) }

    /// Now is Wed Dec 9, 10:00.
    private func timed(_ title: String, day: Int = 10, hour: Int, minute: Int = 0, kind: Item.Kind = .plan) -> Item {
        var item = Item(title: title)
        item.kind = kind
        item.timePrecision = .exact
        item.startAt = at(day, hour, minute)
        return item
    }

    // MARK: - Styles

    func testByTheHourGetsTheMost() {
        let dinner = timed("Dinner", hour: 19)
        let notes = plan([dinner], .byTheHour).filter { $0.itemID == dinner.id }
        XCTAssertEqual(notes.map(\.fireDate), [at(10, 18), at(10, 18, 50), at(10, 20)])
        XCTAssertTrue(Reminders.defaults(for: dinner, planning: .byTheHour, calendar: calendar).nightBefore)
    }

    func testInBetweenGetsOneHeadsUpAndEarlyOnesTheNightBefore() {
        let dinner = timed("Dinner", hour: 19)
        XCTAssertEqual(Reminders.defaults(for: dinner, planning: .inBetween, calendar: calendar),
                       ReminderChoice(nightBefore: false, minutesBefore: [30]))
        let dentist = timed("Dentist", hour: 8, minute: 30)
        XCTAssertTrue(Reminders.defaults(for: dentist, planning: .inBetween, calendar: calendar).nightBefore)
    }

    func testLooseOnlyHearsAboutImportantThings() {
        let dinner = timed("Dinner", hour: 19)
        XCTAssertTrue(plan([dinner], .messy).filter { $0.itemID == dinner.id }.isEmpty, "no heads-up, no check-in")

        var dentist = timed("Dentist", hour: 14)
        dentist.importance = .must
        XCTAssertEqual(plan([dentist], .messy).filter { $0.itemID == dentist.id }.map(\.fireDate), [at(10, 13, 30)])
    }

    func testMyOwnPickWinsOverTheStyle() {
        var dinner = timed("Dinner", hour: 19)
        dinner.reminders = ReminderChoice(nightBefore: false, minutesBefore: [60, 0])
        let notes = plan([dinner], .messy).filter { $0.itemID == dinner.id && $0.kind == .reminder }
        XCTAssertEqual(notes.map(\.fireDate), [at(10, 18), at(10, 19)])
        XCTAssertEqual(notes.last?.body.hasPrefix("Now · "), true)
    }

    // MARK: - Keep reminding me

    func testKeepRemindingAPlanUntilItStarts() {
        var dentist = timed("Dentist", hour: 14)
        dentist.keepReminding = 15
        let notes = plan([dentist]).filter { $0.itemID == dentist.id && $0.kind != .checkIn }
        // 30 min before, then every 15 min until it starts.
        XCTAssertEqual(notes.map(\.fireDate), [at(10, 13, 30), at(10, 13, 45), at(10, 14)])
        XCTAssertEqual(notes.filter { $0.kind == .keep }.count, 2)
    }

    func testKeepRemindingAToDoUntilQuietHours() {
        var vitamins = timed("Take vitamins", hour: 20, kind: .task)
        vitamins.keepReminding = 30
        let keeps = plan([vitamins]).filter { $0.kind == .keep }
        // 8:30, 9:00, 9:30; quiet from 10 PM.
        XCTAssertEqual(keeps.map(\.fireDate), [at(10, 20, 30), at(10, 21), at(10, 21, 30)])
        XCTAssertEqual(keeps.first?.body, "Still open. I'll ask again in 30 min.")
        XCTAssertEqual(keeps.first?.category, .due)
    }

    func testOnMyWayStopsIt() {
        var dentist = timed("Dentist", hour: 14)
        dentist.keepReminding = 15
        let answered = [dentist.id: dentist.startAt!]
        XCTAssertTrue(plan([dentist], answered: answered).filter { $0.kind == .keep }.isEmpty)

        // Moved to another time: it starts fresh.
        var moved = dentist
        moved.startAt = at(10, 16)
        XCTAssertFalse(plan([moved], answered: answered).filter { $0.kind == .keep }.isEmpty)
    }

    func testKeepRemindingHasALimit() {
        var pills = timed("Pills", hour: 10, minute: 15, kind: .task)
        pills.keepReminding = 15
        XCTAssertLessThanOrEqual(plan([pills]).filter { $0.kind == .keep }.count, Reminders.keepLimit)
    }

    func testKeepSummaryReadsRight() {
        var dentist = timed("Dentist", hour: 14)
        dentist.keepReminding = 30
        let text = Reminders.keepSummary(for: dentist, every: 30,
                                         choice: ReminderChoice(nightBefore: false, minutesBefore: [30]))
        XCTAssertTrue(text.hasPrefix("From "))
        XCTAssertTrue(text.contains("until you answer, every 30 min"))
        XCTAssertEqual(Reminders.summary(ReminderChoice(nightBefore: true, minutesBefore: [0, 30]), keep: 60),
                       "30 min before · At the time · the night before · keeps reminding every hour")
    }

    // MARK: - Tomorrow in the evening check-in

    func testEveningCheckInSaysWhatsTomorrowEvenOnAnEmptyDay() {
        var dentist = timed("Dentist", hour: 8, minute: 30)
        dentist.importance = .must
        let dinner = timed("Dinner", hour: 19)

        let sweep = plan([dentist, dinner]).first { $0.kind == .tomorrow && $0.fireDate == at(9, 18, 30) }
        XCTAssertEqual(sweep?.title, "📅 Tomorrow")
        XCTAssertTrue(sweep?.body.contains("Dentist (early start)") ?? false)
        XCTAssertFalse(sweep?.body.contains("Dinner") ?? true, "in between: only early or important ones")

        let hourly = plan([dentist, dinner], .byTheHour).first { $0.kind == .tomorrow && $0.fireDate == at(9, 18, 30) }
        XCTAssertTrue(hourly?.body.contains("Dinner") ?? false, "by the hour: the whole day")
    }
}

/// Demure, Dynamic, Loud, and changing a row.
final class NotificationStyleTests: XCTestCase {
    func testStylesFillInCustomize() {
        var settings = NotificationSettings()
        XCTAssertEqual(settings.style, .dynamic)
        XCTAssertEqual(settings.level(for: .must), .big)
        XCTAssertEqual(settings.level(for: .habit), .quiet)

        settings.pick(.demure)
        XCTAssertTrue(NotificationGroup.allCases.allSatisfy { settings.level(for: $0) == .normal })

        settings.pick(.loud)
        XCTAssertEqual(settings.level(for: .sweep), .big)
        XCTAssertEqual(settings.level(for: .plan), .big)
    }

    func testChangingARowAndPickingAgain() {
        var settings = NotificationSettings()
        settings.set(.big, for: .sweep)
        XCTAssertEqual(settings.level(for: .sweep), .big)
        settings.set(.normal, for: .sweep)  // back to the style's own: no change kept
        XCTAssertTrue(settings.changes.isEmpty)

        settings.set(.quiet, for: .plan)
        settings.pick(.dynamic)
        XCTAssertEqual(settings.level(for: .plan), .normal, "picking a style starts over")
    }

    func testSavedOnThisPhone() {
        let defaults = UserDefaults(suiteName: "NotificationStyleTests")!
        defaults.removePersistentDomain(forName: "NotificationStyleTests")
        var settings = NotificationSettings()
        settings.pick(.loud)
        settings.set(.quiet, for: .habit)
        NotificationSettings.save(settings, defaults)
        XCTAssertEqual(NotificationSettings.current(defaults), settings)
    }

    func testItemsFollowTheirRow() {
        var rent = Item(title: "Rent")
        rent.importance = .must
        var dinner = Item(title: "Dinner")
        dinner.kind = .plan
        XCTAssertEqual(NotificationGroup.of(rent), .must)
        XCTAssertEqual(NotificationGroup.of(dinner), .plan)
        XCTAssertEqual(NotificationGroup.of(Item(title: "Dishes")), .todo)
    }
}
