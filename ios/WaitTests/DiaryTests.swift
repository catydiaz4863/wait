import XCTest
@testable import Wait

/// 📸 Diary lists (65): days, months, the streak, and when reminders and blocks go.
final class DiaryTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func date(_ day: String, _ hour: Int = 12) -> Date {
        let midnight = Habits.date(fromKey: day, calendar: calendar)!
        return calendar.date(byAdding: .hour, value: hour, to: midnight)!
    }

    private func entry(_ day: String?, added: String = "2026-12-24", list: String = "d") -> ListEntry {
        var entry = ListEntry(listId: list, text: day ?? "")
        entry.day = day
        entry.createdAt = date(added)
        return entry
    }

    private var diary: ItemList {
        var list = ItemList(name: "Outfit of the day")
        list.id = "d"
        list.addOns = ListAddOns().with(photos: true).with(diary: true)
        return list
    }

    func testDiaryIsASwitchThatStartsOffAndSurvivesOldApps() throws {
        XCTAssertFalse(ListAddOns().diary)
        let old = try JSONDecoder().decode(ListAddOns.self, from: Data(#"{"link":true}"#.utf8))
        XCTAssertFalse(old.diary)
        let saved = try JSONDecoder().decode(ListAddOns.self, from: JSONEncoder().encode(ListAddOns().with(diary: true)))
        XCTAssertTrue(saved.diary)
        XCTAssertTrue(diary.isDiary)
        XCTAssertFalse(ItemList(name: "Groceries", kind: .shopping).isDiary)
    }

    func testAThingsDayIsThePickedOneElseTheDayItWasAdded() {
        XCTAssertEqual(Diary.day(entry("2026-12-20"), calendar: calendar), "2026-12-20")
        XCTAssertEqual(Diary.day(entry(nil, added: "2026-12-22"), calendar: calendar), "2026-12-22")
        XCTAssertEqual(Diary.day(entry("not a day", added: "2026-12-21"), calendar: calendar), "2026-12-21")
    }

    func testNewestFirstByMonth() {
        let months = Diary.months([entry("2026-11-30"), entry("2026-12-24"), entry("2025-12-31"), entry("2026-12-02")],
                                  now: date("2026-12-24"), calendar: calendar)
        XCTAssertEqual(months.map(\.title), ["DECEMBER", "NOVEMBER", "DECEMBER 2025"])
        XCTAssertEqual(months[0].entries.map(\.text), ["2026-12-24", "2026-12-02"])
    }

    func testStreakCountsBackAndTodayNotDoneYetDoesntBreakIt() {
        let days = [entry("2026-12-21"), entry("2026-12-22"), entry("2026-12-23"), entry("2026-12-19")]
        XCTAssertEqual(Diary.streak(days, now: date("2026-12-24"), calendar: calendar), 3)
        XCTAssertEqual(Diary.streak(days + [entry("2026-12-24")], now: date("2026-12-24"), calendar: calendar), 4)
        XCTAssertEqual(Diary.streak(days, now: date("2026-12-26"), calendar: calendar), 0)
        XCTAssertEqual(Diary.streak([], now: date("2026-12-24"), calendar: calendar), 0)
    }

    func testRemindersSkipDoneDaysPastTimesAndOtherWeekdays() {
        var reminder = DiaryReminder()
        reminder.on = true
        reminder.emoji = "👕"
        // Thu Dec 24, 9 AM: today's 8 AM has passed; Fri 25 is done.
        let planned = DiaryReminders.planned(lists: [diary], entries: [entry("2026-12-25")], now: date("2026-12-24", 9),
                                             calendar: calendar, reminder: { _ in reminder })
        XCTAssertEqual(planned.first?.id, "wait.diary.d.2026-12-26")
        XCTAssertEqual(planned.count, 5)
        XCTAssertEqual(planned.first?.title, "👕 Outfit of the day")
        XCTAssertEqual(planned.first?.body, "Tap to take today’s picture")

        reminder.days = DiaryReminder.weekdays
        let weekdays = DiaryReminders.planned(lists: [diary], entries: [], now: date("2026-12-24", 9),
                                              calendar: calendar, reminder: { _ in reminder })
        XCTAssertFalse(weekdays.map(\.id).contains("wait.diary.d.2026-12-26"))  // a Saturday

        reminder.on = false
        XCTAssertTrue(DiaryReminders.planned(lists: [diary], entries: [], now: date("2026-12-24", 9),
                                             calendar: calendar, reminder: { _ in reminder }).isEmpty)
    }

    func testNoRemindersForListsThatArentDiariesOrAreDeleted() {
        var reminder = DiaryReminder()
        reminder.on = true
        var gone = diary
        gone.deletedAt = Date()
        var plain = diary
        plain.addOns = ListAddOns()
        XCTAssertTrue(DiaryReminders.planned(lists: [gone, plain], entries: [], now: date("2026-12-24", 6),
                                             calendar: calendar, reminder: { _ in reminder }).isEmpty)
    }

    func testCalendarBlocksShowDoneDaysOnlyWhenTurnedOn() {
        var reminder = DiaryReminder()
        reminder.on = true
        let blocks = DiaryReminders.blocks(lists: [diary], entries: [entry("2026-12-23")],
                                           from: date("2026-12-23", 0), to: date("2026-12-25", 0),
                                           calendar: calendar, reminder: { _ in reminder })
        XCTAssertEqual(blocks.map(\.done), [true, false])
        XCTAssertEqual(blocks.first?.start, date("2026-12-23", 8))
        reminder.calendar = false
        XCTAssertTrue(DiaryReminders.blocks(lists: [diary], entries: [], from: date("2026-12-23", 0), to: date("2026-12-25", 0),
                                            calendar: calendar, reminder: { _ in reminder }).isEmpty)
    }

    func testReminderSummaryAndSaving() {
        var reminder = DiaryReminder()
        XCTAssertTrue(reminder.summary(calendar: calendar).hasPrefix("Every day at "))
        reminder.days = DiaryReminder.weekdays
        XCTAssertTrue(reminder.summary(calendar: calendar).hasPrefix("Weekdays at "))
        reminder.days = [1, 7]
        XCTAssertTrue(reminder.summary(calendar: calendar).hasPrefix("Sun, Sat at "))

        let defaults = UserDefaults(suiteName: "DiaryTests")!
        defaults.removePersistentDomain(forName: "DiaryTests")
        XCTAssertFalse(DiaryReminder.get("x", defaults: defaults).on)
        reminder.on = true
        DiaryReminder.set(reminder, for: "x", defaults: defaults)
        XCTAssertEqual(DiaryReminder.get("x", defaults: defaults), reminder)
        DiaryReminder.forget("x", defaults: defaults)
        XCTAssertFalse(DiaryReminder.get("x", defaults: defaults).on)
    }

    func testDiaryTemplatesAndHomeLine() {
        let diaries = ListStarter.all.filter(\.addOns.diary).map(\.name)
        XCTAssertEqual(diaries, ["Outfit of the day", "Journal", "Notes", "Plant care", "Reading log"])
        XCTAssertEqual(ListStarter.all.filter(\.reminds).map(\.name), ["Outfit of the day"])
        XCTAssertEqual(ListsHome.subtitle(diary, open: 12, done: 0), "12 so far")
    }
}
