import Foundation

/// The habit side of a capture: my habits go up with short refs ("h1") and the days
/// I did them lately; "went to the gym" comes back as a check for a day. Pure, unit-tested.

struct KnownHabit: Encodable, Equatable {
    var ref: String
    var name: String
    var perWeek: Int
    /// Days done in the last two weeks, "2026-12-08".
    var days: [String]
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
            context.wire.append(KnownHabit(ref: ref, name: habit.name, perWeek: habit.perWeek, days: recent))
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

extension CaptureMapper {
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
