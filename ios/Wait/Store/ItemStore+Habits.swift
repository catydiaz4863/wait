import Foundation
import GRDB

/// Habits and check-ins. Not items: no events, no notifications, no calendar.
/// See Logic/Habits.swift.
extension ItemStore {
    /// Home shows the first this many, so the row stays a glance (the Habits tab has all).
    static let habitLimit = 5

    /// Plenty for a routine's steps.
    static let habitNotesLimit = 2000

    @discardableResult
    func addHabit(name: String, emoji: String, perWeek: Int, place: Place? = nil) -> Habit? {
        guard let name = Self.nonEmpty(name) else { return nil }
        let habit = Habit(name: name, emoji: Self.oneEmoji(emoji), perWeek: Self.clampPerWeek(perWeek), place: place)
        write { db in try habit.insert(db) }
        return habit
    }

    func update(_ habit: Habit) {
        guard let name = Self.nonEmpty(habit.name) else { return }
        var changed = habit
        changed.name = name
        changed.emoji = Self.oneEmoji(habit.emoji)
        changed.perWeek = Self.clampPerWeek(habit.perWeek)
        changed.notes = habit.noteText.map { String($0.prefix(Self.habitNotesLimit)) }
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    /// Drag to reorder (the Habits tab). Every habit gets its place, so the order holds on
    /// every phone; only the ones that moved are saved.
    func moveHabits(fromOffsets source: IndexSet, toOffset destination: Int) {
        var ordered = habits
        ordered.move(fromOffsets: source, toOffset: destination)
        let now = Date()
        let changed = ordered.enumerated().compactMap { index, habit -> Habit? in
            guard habit.position != Double(index) else { return nil }
            var moved = habit
            moved.position = Double(index)
            moved.updatedAt = now
            return moved
        }
        guard !changed.isEmpty else { return }
        write { db in
            for habit in changed { try Self.saveRecord(habit, db) }
        }
    }

    /// Its check-ins stay in the backup, but nothing shows them.
    func deleteHabit(_ habit: Habit) {
        var gone = habit
        gone.deletedAt = Date()
        gone.updatedAt = Date()
        write { db in try Self.saveRecord(gone, db) }
    }

    /// Did it on `day` / undo that. Returns whether it's now checked.
    @discardableResult
    func toggleCheck(_ habit: Habit, on day: Date, calendar: Calendar = .current) -> Bool {
        let key = Habits.dayKey(day, calendar: calendar)
        let id = HabitCheck.id(habitId: habit.id, day: key)
        let now = Date()
        var checked = false
        write { db in
            // Deleted ones too: checking again brings the same record back.
            if var check = try HabitCheck.fetchOne(db, key: id) {
                check.deletedAt = check.deletedAt == nil ? now : nil
                check.updatedAt = now
                checked = check.deletedAt == nil
                try Self.saveRecord(check, db)
            } else {
                try Self.saveRecord(HabitCheck(habitId: habit.id, day: key, now: now), db)
                checked = true
            }
        }
        return checked
    }

    /// Logs or un-logs one day (from a My places notification). Returns false if it already was.
    @discardableResult
    func setCheck(_ habit: Habit, on day: Date, checked: Bool, calendar: Calendar = .current) -> Bool {
        let key = Habits.dayKey(day, calendar: calendar)
        guard checkedDays(habit).contains(key) != checked else { return false }
        write { db in try Self.setHabitCheck(habit, day: key, checked: checked, at: Date(), db) }
        return true
    }

    /// Logs or un-logs one day, inside a write. Deleted check-ins come back as the same record.
    static func setHabitCheck(_ habit: Habit, day: String, checked: Bool, at stamp: Date, _ db: Database) throws {
        let id = HabitCheck.id(habitId: habit.id, day: day)
        if var check = try HabitCheck.fetchOne(db, key: id) {
            guard (check.deletedAt == nil) != checked else { return }
            check.deletedAt = checked ? nil : stamp
            check.updatedAt = stamp
            try saveRecord(check, db)
        } else if checked {
            try saveRecord(HabitCheck(habitId: habit.id, day: day, now: stamp), db)
        }
    }

    /// The days I did it, as "2026-12-09".
    func checkedDays(_ habit: Habit) -> Set<String> {
        Set(habitChecks.lazy.filter { $0.habitId == habit.id }.map(\.day))
    }

    func progress(_ habit: Habit, now: Date = Date(), calendar: Calendar = .current) -> Habits.Progress {
        Habits.progress(habit, days: checkedDays(habit), now: now, calendar: calendar)
    }

    // MARK: - "It's a habit" is celebrated once

    static let celebratedHabitsKey = "celebratedHabits"

    /// True the first time this habit reaches ⭐ (and remembers it).
    func celebrates(_ habit: Habit, _ progress: Habits.Progress, defaults: UserDefaults = .standard) -> Bool {
        guard progress.stage == .habit else { return false }
        var seen = Set(defaults.stringArray(forKey: Self.celebratedHabitsKey) ?? [])
        guard seen.insert(habit.id).inserted else { return false }
        defaults.set(Array(seen), forKey: Self.celebratedHabitsKey)
        return true
    }

    // MARK: - Helpers

    private static func clampPerWeek(_ value: Int) -> Int {
        min(max(value, Habit.perWeekRange.lowerBound), Habit.perWeekRange.upperBound)
    }

    /// The first emoji (or character) typed, else ✨.
    private static func oneEmoji(_ text: String) -> String {
        nonEmpty(text).flatMap { text in text.first.map { String($0) } } ?? "✨"
    }
}
