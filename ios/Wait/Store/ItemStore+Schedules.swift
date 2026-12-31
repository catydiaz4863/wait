import Foundation
import GRDB

/// Work and school hours. Not items: they never show as plans, only as context
/// (see Logic/Schedules.swift).
extension ItemStore {
    /// New or changed: saves it (and syncs it).
    func save(_ schedule: Schedule) {
        var changed = schedule
        changed.name = Self.nonEmpty(schedule.name) ?? (schedule.area == .school ? "School" : "Work")
        if changed.area == .personal { changed.area = .work }
        changed.week = Self.cleanWeek(schedule.week)
        changed.shifts = Array(Set(schedule.shifts)).sorted { ($0.day, $0.start) < ($1.day, $1.start) }
        changed.offDays = Array(Set(schedule.offDays)).sorted()
        changed.updatedAt = Date()
        if !isTesting { ScheduleNotes.noteAdded(before: schedules.first { $0.id == schedule.id }, after: changed) }
        write { db in try Self.saveRecord(changed, db) }
        if schedule.deletedAt == nil { SetupAnswers.addToPlate(changed.area) }
    }

    /// Removing a schedule: what already happened stays on the calendar for looking back,
    /// and everything from today on goes (W4). One made today, with nothing in the past, just goes.
    func deleteSchedule(_ schedule: Schedule, now: Date = Date(), calendar: Calendar = .current) {
        var gone = schedule
        let today = Habits.dayKey(now, calendar: calendar)
        let hasPast = schedule.createdAt < calendar.startOfDay(for: now) || schedule.shifts.contains { $0.day < today }
        if hasPast {
            gone.endedOn = today
        } else {
            gone.deletedAt = now
        }
        gone.updatedAt = now
        write { db in try Self.saveRecord(gone, db) }
    }

    /// Work and school stretches between two moments.
    func scheduleBlocks(from: Date, to: Date, calendar: Calendar = .current) -> [Schedules.Block] {
        Schedules.blocks(schedules, from: from, to: to, calendar: calendar)
    }

    /// One entry per weekday and start, hours kept in range.
    private static func cleanWeek(_ week: [Schedule.DayHours]) -> [Schedule.DayHours] {
        var seen = Set<String>()
        return week.compactMap { day in
            guard (1...7).contains(day.weekday), day.start != day.end else { return nil }
            let clean = Schedule.DayHours(weekday: day.weekday, start: day.start % (24 * 60), end: day.end % (24 * 60))
            return seen.insert("\(clean.weekday)-\(clean.start)").inserted ? clean : nil
        }
    }
}

extension ItemStore {
    /// How far ahead work hours count when picking free times.
    static let workDaysAhead = 42

    /// My items plus my work and school hours (and habit times I put on my calendar)
    /// as stand-in plans: what picking a free time goes around. The stand-ins are never saved.
    func itemsWithWork(now: Date = Date(), calendar: Calendar = .current) -> [Item] {
        let shownHabits = habits.contains { $0.onCalendar == true && $0.hasUsualTime }
        let phone = phoneBusy  // calendar events (only timed ones not marked free)
        guard !schedules.isEmpty || shownHabits || !phone.isEmpty,
              let end = calendar.date(byAdding: .day, value: Self.workDaysAhead, to: now) else { return items }
        return items + phone + Schedules.busyItems(typedSchedules, from: now, to: end, calendar: calendar)
            + Habits.busyItems(habits, from: now, to: end, calendar: calendar)
    }
}
