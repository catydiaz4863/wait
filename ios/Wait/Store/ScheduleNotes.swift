import Foundation

/// What wait. remembers about my schedules, on this phone only (UserDefaults): the
/// weekdays I added new shifts on, a "Not yet" to the next-schedule ask, and the early
/// shifts I said No thanks to a wake-up for. Small, and nothing about where I work.
enum ScheduleNotes {
    private static let addsKey = "scheduleAddDays"
    private static let notYetKey = "scheduleNotYet"
    private static let declinedKey = "scheduleWakeDeclined"

    /// Weekdays (1 = Sunday) I added a new week of shifts on, per schedule, the last 6.
    static func addDays(_ scheduleId: String, defaults: UserDefaults = .standard) -> [Int] {
        (defaults.dictionary(forKey: addsKey) as? [String: [Int]])?[scheduleId] ?? []
    }

    static func noteAdded(before: Schedule?, after: Schedule, now: Date = Date(), calendar: Calendar = .current,
                          defaults: UserDefaults = .standard) {
        guard WorkDay.addedNewWeek(before: before, after: after) else { return }
        var all = defaults.dictionary(forKey: addsKey) as? [String: [Int]] ?? [:]
        all[after.id] = Array(((all[after.id] ?? []) + [calendar.component(.weekday, from: now)]).suffix(6))
        defaults.set(all, forKey: addsKey)
        // New shifts are in: a "Not yet" from before is answered.
        var notYet = defaults.dictionary(forKey: notYetKey) as? [String: String] ?? [:]
        notYet[after.id] = nil
        defaults.set(notYet, forKey: notYetKey)
    }

    /// The day I said "Not yet" to the ask, "2026-12-20".
    static func notYet(_ scheduleId: String, defaults: UserDefaults = .standard) -> String? {
        (defaults.dictionary(forKey: notYetKey) as? [String: String])?[scheduleId]
    }

    static func sayNotYet(_ scheduleId: String, now: Date = Date(), calendar: Calendar = .current,
                          defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: notYetKey) as? [String: String] ?? [:]
        // The second "Not yet" keeps the first day, so it doesn't ask again after it.
        if all[scheduleId] == nil { all[scheduleId] = Habits.dayKey(now, calendar: calendar) }
        else { all[scheduleId] = "done" }
        defaults.set(all, forKey: notYetKey)
    }

    /// Early shifts I said No thanks to a wake-up for (shift ids). Old ones are dropped.
    static func declined(defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: declinedKey) ?? [])
    }

    static func decline(_ shiftId: String, defaults: UserDefaults = .standard) {
        defaults.set(Array((declined(defaults: defaults).union([shiftId])).sorted().suffix(20)), forKey: declinedKey)
    }

    /// The switches and answers, for the notification planner.
    static func reminders(for schedules: [Schedule], defaults: UserDefaults = .standard) -> WorkReminders {
        var reminders = WorkReminders(
            nightBefore: WorkDay.isOn(WorkDay.nightBeforeKey, in: defaults),
            earlyWake: WorkDay.isOn(WorkDay.earlyWakeKey, in: defaults),
            askNext: WorkDay.isOn(WorkDay.askNextKey, in: defaults))
        for schedule in schedules {
            reminders.addDays[schedule.id] = addDays(schedule.id, defaults: defaults)
            reminders.notYet[schedule.id] = notYet(schedule.id, defaults: defaults)
        }
        return reminders
    }
}
