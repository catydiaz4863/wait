import Foundation

/// What the home and lock screen widgets show: a small copy of what's coming up, the
/// app writes it to a folder only this phone's wait. and its widgets can read. It never
/// leaves the phone. Pure helpers below pick what each widget shows at a given time.
enum WaitWidgetData {
    static let appGroup = "group.com.waitplanner.wait"
    static let kind = "WaitWidgets"

    struct Entry: Codable, Hashable, Identifiable {
        enum Kind: String, Codable { case plan, todo, shift }
        var id: String
        var title: String
        var kind: Kind
        /// The day it's on (start of day).
        var day: Date
        /// Nil: anytime that day.
        var start: Date?
        var end: Date?
        var allDay = false
        var place: String?
        var must = false
        var maybe = false
        /// From the phone's calendar: read only, no check-off.
        var fromPhone = false
    }

    /// How busy one day is, for the week glance.
    struct DayBars: Codable, Hashable {
        var day: Date
        var plans: Int
        var todos: Int
        var shift: Bool
    }

    struct Snapshot: Codable, Equatable {
        var made: Date
        var entries: [Entry]
        /// Done per day ("2026-12-16" → 2).
        var done: [String: Int]
        /// Two weeks from this Monday.
        var week: [DayBars]
        /// The theme's color, as 0xRRGGBB.
        var accent: Int

        static let empty = Snapshot(made: .distantPast, entries: [], done: [:], week: [], accent: 0x9D5F6B)
    }

    // MARK: - Saving and reading

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget.json")
    }

    static func save(_ snapshot: Snapshot) {
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func load() -> Snapshot {
        guard let url, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return .empty }
        return snapshot
    }

    // MARK: - What shows when

    /// Over: it ended (or, with no end, started over an hour ago).
    static func isOver(_ entry: Entry, at now: Date) -> Bool {
        guard let start = entry.start else { return false }
        return (entry.end ?? start.addingTimeInterval(3600)) <= now
    }

    /// Things with a time, soonest first, that haven't started yet (or just did). No shifts.
    static func next(_ snapshot: Snapshot, at now: Date) -> [Entry] {
        snapshot.entries
            .filter { $0.kind != .shift && !$0.allDay && $0.start != nil }
            .filter { ($0.start ?? now) > now.addingTimeInterval(-15 * 60) && !isOver($0, at: now) }
            .sorted { $0.start! < $1.start! }
    }

    /// Today: how many left, how many done.
    static func today(_ snapshot: Snapshot, at now: Date, calendar: Calendar) -> (left: Int, done: Int) {
        let day = calendar.startOfDay(for: now)
        let left = snapshot.entries.filter { $0.kind != .shift && $0.day == day && !isOver($0, at: now) }.count
        return (left, snapshot.done[dayKey(day, calendar: calendar)] ?? 0)
    }

    /// The agenda: each day from today with something on it, `days` days in all.
    static func agenda(
        _ snapshot: Snapshot, at now: Date, days: Int, calendar: Calendar
    ) -> [(day: Date, entries: [Entry])] {
        let today = calendar.startOfDay(for: now)
        guard let last = calendar.date(byAdding: .day, value: days, to: today) else { return [] }
        let shown = snapshot.entries.filter { $0.day >= today && $0.day < last && !isOver($0, at: now) }
        return Dictionary(grouping: shown, by: \.day)
            .sorted { $0.key < $1.key }
            .map { day, entries in
                // Shifts on top, then all-day, then by time, then anytime.
                (day, entries.sorted { a, b in
                    func rank(_ e: Entry) -> Int { e.kind == .shift ? 0 : e.allDay ? 1 : e.start == nil ? 3 : 2 }
                    if rank(a) != rank(b) { return rank(a) < rank(b) }
                    return (a.start ?? .distantFuture) < (b.start ?? .distantFuture)
                })
            }
    }

    /// This week, Monday to Sunday.
    static func week(_ snapshot: Snapshot, at now: Date, calendar: Calendar) -> [DayBars] {
        let start = monday(of: now, calendar: calendar)
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return snapshot.week.first { calendar.isDate($0.day, inSameDayAs: day) }
                ?? DayBars(day: day, plans: 0, todos: 0, shift: false)
        }
    }

    static func monday(of date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)  // 1 = Sunday
        return calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: day) ?? day
    }

    /// When the widget should look again: each start and end in the next day, and midnight.
    static func refreshTimes(_ snapshot: Snapshot, after now: Date, calendar: Calendar) -> [Date] {
        let horizon = now.addingTimeInterval(24 * 3600)
        var times = snapshot.entries.flatMap { entry -> [Date] in
            guard let start = entry.start else { return [] }
            return [start.addingTimeInterval(-15 * 60), start, entry.end ?? start.addingTimeInterval(3600)]
        }
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
            times.append(midnight)
        }
        return Array(Set(times.filter { $0 > now && $0 <= horizon }).sorted().prefix(40))
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
