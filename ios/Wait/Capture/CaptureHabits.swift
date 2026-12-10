import Foundation

/// The habit side of a capture: my habits go up with short refs ("h1") and the days
/// I did them lately; "went to the gym" comes back as a check for a day. Pure, unit-tested.

struct KnownHabit: Encodable, Equatable {
    var ref: String
    var name: String
    var perWeek: Int
    /// Days done in the last two weeks, "2026-12-08".
    var days: [String]
    /// "Mon, Wed, Fri 6 PM – 7 PM · Planet Fitness", or "".
    var usual: String = ""
}

struct HabitContext {
    var habits: [String: Habit] = [:]
    /// Every day each habit was done (by habit id), to skip what's already logged.
    var days: [String: Set<String>] = [:]
    var wire: [KnownHabit] = []

    static let maxHabits = 20
    /// How far back the days sent along go.
    static let recentDays = 14
    /// How far back the chat can log (the backend checks the same).
    static let daysBack = 60

    static func build(habits: [Habit], checks: [HabitCheck], now: Date, calendar: Calendar) -> HabitContext {
        var context = HabitContext()
        let since = calendar.date(byAdding: .day, value: -recentDays, to: now).map {
            Habits.dayKey($0, calendar: calendar)
        } ?? ""
        for check in checks where check.deletedAt == nil {
            context.days[check.habitId, default: []].insert(check.day)
        }
        for (index, habit) in habits.filter({ $0.deletedAt == nil }).prefix(maxHabits).enumerated() {
            let ref = "h\(index + 1)"
            context.habits[ref] = habit
            let recent = (context.days[habit.id] ?? []).filter { $0 > since }.sorted()
            context.wire.append(KnownHabit(
                ref: ref, name: habit.name, perWeek: habit.perWeek, days: recent, usual: Habits.usualSummary(habit)))
        }
        return context
    }
}

/// "Went to the gym" from the backend.
struct HabitCheckWire: Decodable, Equatable {
    enum Kind: String, Decodable { case check, uncheck }

    var type: Kind
    var habitRef: String
    var date: String
}

/// A habit day a capture logged or un-logged. Undo flips it back.
struct HabitChange: Identifiable, Equatable {
    var habit: Habit
    /// "2026-12-08".
    var day: String
    /// Logged (true) or un-logged (false) by this capture.
    var checked: Bool

    var id: String { HabitCheck.id(habitId: habit.id, day: day) }
}

/// "Make reading a habit" / "I usually go 6–7" from the backend.
struct HabitActionWire: Decodable, Equatable {
    enum Kind: String, Decodable { case create, update }

    var type: Kind
    var habitRef: String
    var name: String
    var emoji: String
    /// 0 = keep.
    var perWeek: Int
    var place: String
    /// "18:00-19:00", "off" to clear, "" to keep.
    var time: String
    /// ["mon", "wed"], [] to clear, nil to keep.
    var days: [String]?
    /// "yes", "no", "" to keep.
    var calendar: String
}

/// A habit a capture made or changed. Undo deletes a new one or puts it back.
struct HabitEdit: Identifiable, Equatable {
    var before: Habit?
    var after: Habit
    var id: String { after.id }
}

extension CaptureMapper {
    private static let habitDayCodes = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    /// What the chat's habit actions do to my habits. Unknown refs are skipped, and
    /// a new habit named like one I have changes that one instead.
    static func habitEdits(_ wires: [HabitActionWire], context: HabitContext, now: Date) -> [HabitEdit] {
        var edits: [HabitEdit] = []
        for wire in wires {
            let name = wire.name.trimmingCharacters(in: .whitespacesAndNewlines)
            var habit: Habit
            var before: Habit?
            let known = wire.type == .update
                ? context.habits[wire.habitRef]
                : context.habits.values.first { $0.name.lowercased() == name.lowercased() }
            if let known {
                if let index = edits.firstIndex(where: { $0.after.id == known.id }) {
                    before = edits[index].before
                    habit = edits.remove(at: index).after
                } else {
                    before = known
                    habit = known
                }
                if !name.isEmpty { habit.name = String(name.prefix(80)) }
            } else {
                guard wire.type == .create, !name.isEmpty,
                      !edits.contains(where: { $0.before == nil && $0.after.name.lowercased() == name.lowercased() }) else { continue }
                habit = Habit(name: String(name.prefix(80)), createdAt: now, updatedAt: now)
                habit.perWeek = 3
            }
            if let emoji = wire.emoji.first { habit.emoji = String(emoji) }
            if Habit.perWeekRange.contains(wire.perWeek) { habit.perWeek = wire.perWeek }
            let place = wire.place.trimmingCharacters(in: .whitespacesAndNewlines)
            if !place.isEmpty, habit.place?.name.lowercased() != place.lowercased() {
                habit.usualPlace = String(place.prefix(120))
                if habit.place != nil { habit.place = nil }
            }
            if wire.time == "off" {
                habit.usualStart = nil
                habit.usualEnd = nil
            } else {
                let parts = wire.time.split(separator: "-").map(String.init)
                if parts.count == 2, let start = minutes(parts[0]), let end = minutes(parts[1]), start != end {
                    habit.usualStart = start
                    habit.usualEnd = end
                }
            }
            if let days = wire.days {
                let weekdays = Set(days.compactMap { habitDayCodes.firstIndex(of: $0).map { $0 + 1 } })
                habit.usualDays = weekdays.isEmpty ? nil : weekdays.sorted()
            }
            if wire.calendar == "yes" { habit.onCalendar = true }
            if wire.calendar == "no" { habit.onCalendar = false }
            guard habit != before else { continue }
            habit.updatedAt = now
            edits.append(HabitEdit(before: before, after: habit))
        }
        return edits
    }

    /// "New habit: 📚 Read, 4× a week", "Gym: usually Mon, Wed 6 PM – 7 PM".
    static func habitEditLine(_ edit: HabitEdit) -> String {
        let habit = edit.after
        let usual = Habits.usualSummary(habit)
        guard let before = edit.before else {
            return "New habit: \(habit.emoji) \(habit.name), \(habit.rhythm.lowercased())" + (usual.isEmpty ? "" : " · \(usual)")
        }
        if Habits.usualSummary(before) != usual, !usual.isEmpty {
            let shown = habit.onCalendar == true && habit.hasUsualTime ? " (on your calendar)" : ""
            return "\(habit.emoji) \(habit.name): usually \(usual)\(shown)"
        }
        if before.onCalendar != habit.onCalendar {
            return "\(habit.emoji) \(habit.name): " + (habit.onCalendar == true ? "on your calendar" : "off your calendar")
        }
        return "Updated \(habit.emoji) \(habit.name), \(habit.rhythm.lowercased())"
    }

    /// Checks for my habits on real days, up to today and at most 60 days back.
    /// Days already in that state are skipped, so Undo never undoes more than happened.
    static func habitChanges(
        _ wires: [HabitCheckWire], context: HabitContext, now: Date, calendar: Calendar
    ) -> [HabitChange] {
        let today = Habits.dayKey(now, calendar: calendar)
        let earliest = calendar.date(byAdding: .day, value: -HabitContext.daysBack, to: now).map {
            Habits.dayKey($0, calendar: calendar)
        } ?? today
        var changes: [HabitChange] = []
        for wire in wires {
            guard let habit = context.habits[wire.habitRef],
                  let date = Habits.date(fromKey: wire.date, calendar: calendar),
                  Habits.dayKey(date, calendar: calendar) == wire.date,  // a real day, not Feb 30
                  wire.date <= today, wire.date >= earliest,
                  !changes.contains(where: { $0.habit.id == habit.id && $0.day == wire.date }) else { continue }
            let checked = wire.type == .check
            let isChecked = context.days[habit.id]?.contains(wire.date) ?? false
            guard checked != isChecked else { continue }
            changes.append(HabitChange(habit: habit, day: wire.date, checked: checked))
        }
        return changes
    }

    /// "today", "yesterday", "Monday" (this past week), "Nov 20".
    static func habitDayName(_ day: String, now: Date, calendar: Calendar) -> String {
        guard let date = Habits.date(fromKey: day, calendar: calendar) else { return day }
        let days = calendar.dateComponents([.day], from: date, to: calendar.startOfDay(for: now)).day ?? 0
        let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
        switch days {
        case 0: return "today"
        case 1: return "yesterday"
        case 2..<7: return date.formatted(style.weekday(.wide))
        default: return date.formatted(style.month(.abbreviated).day())
        }
    }
}
