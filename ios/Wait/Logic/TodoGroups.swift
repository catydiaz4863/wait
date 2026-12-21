import Foundation

/// ✅ To-dos (49.2): every open to-do in one place, dated or not. Pure logic, unit-tested.
///
/// - Today: today's to-dos, ones due today, and ones whose day passed (still not done).
/// - This week: the next 7 days (by day, or by when they're due).
/// - Later: further out.
/// - Anytime: no date. Nothing puts these on the calendar by itself.
/// - Maybe someday: plans without a date (the old Someday pile).
struct TodoGroups: Equatable {
    var today: [Item] = []
    var thisWeek: [Item] = []
    var later: [Item] = []
    var anytime: [Item] = []
    var someday: [Item] = []
    /// Checked off today: shown crossed out under Today.
    var doneToday: [Item] = []

    var openCount: Int { today.count + thisWeek.count + later.count + anytime.count }

    /// Whether it belongs in To-dos at all: a to-do of mine (not a work session).
    static func isTodo(_ item: Item) -> Bool {
        item.kind == .task && item.deletedAt == nil && item.sessionFor == nil
    }

    static func build(_ items: [Item], letGo: Set<String> = [], now: Date, calendar: Calendar) -> TodoGroups {
        var groups = TodoGroups()
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let horizon = calendar.date(byAdding: .day, value: 8, to: today) ?? today

        for item in items where item.deletedAt == nil {
            if item.kind == .plan {
                if item.status == .open, item.startAt == nil, item.dueAt == nil { groups.someday.append(item) }
                continue
            }
            guard isTodo(item) else { continue }
            if item.status == .done {
                if let done = item.completedAt, calendar.isDate(done, inSameDayAs: now) { groups.doneToday.append(item) }
                continue
            }
            guard item.status == .open, !letGo.contains(item.id) else { continue }
            guard let day = day(of: item, calendar: calendar) else {
                groups.anytime.append(item)
                continue
            }
            if day < tomorrow {
                groups.today.append(item)
            } else if day < horizon {
                groups.thisWeek.append(item)
            } else {
                groups.later.append(item)
            }
        }

        let byDay: (Item, Item) -> Bool = { a, b in
            let da = sortDate(of: a, calendar: calendar), db = sortDate(of: b, calendar: calendar)
            if da != db { return da < db }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        groups.today.sort(by: byDay)
        groups.thisWeek.sort(by: byDay)
        groups.later.sort(by: byDay)
        groups.anytime.sort { a, b in
            if a.importance != b.importance { return a.importance == .must }
            return a.createdAt > b.createdAt
        }
        groups.someday.sort { $0.createdAt > $1.createdAt }
        groups.doneToday.sort { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        return groups
    }

    /// The day it's on (the first day of a range), else the day it's due. Nil: no date.
    static func day(of item: Item, calendar: Calendar) -> Date? {
        if let span = item.daySpan(in: calendar) { return span.first }
        return item.dueAt.map { calendar.startOfDay(for: $0) }
    }

    private static func sortDate(of item: Item, calendar: Calendar) -> Date {
        item.startAt ?? item.dueAt ?? .distantFuture
    }

    /// The tag on a row: "2:00 PM", "Today", "Thu", "Fri 10:00 AM", "Due Fri", "From Mon".
    static func tag(_ item: Item, now: Date, calendar: Calendar) -> String? {
        let today = calendar.startOfDay(for: now)
        guard let day = day(of: item, calendar: calendar) else { return nil }
        let isToday = day == today
        let daysAway = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        let name = isToday ? "Today"
            : abs(daysAway) > 6 ? format(day, .dateTime.month(.abbreviated).day(), calendar)
            : format(day, .dateTime.weekday(.abbreviated), calendar)
        if day < today { return "From " + name }
        if item.startAt == nil, item.dueAt != nil { return "Due " + name }
        if isTimed(item), let start = item.startAt {
            let time = format(start, .dateTime.hour().minute(), calendar)
            return isToday ? time : name + " " + time
        }
        if item.timePrecision == .partOfDay, let part = item.partOfDay {
            return isToday ? part.label : name + " · " + part.label
        }
        return name
    }

    private static func format(_ date: Date, _ style: Date.FormatStyle, _ calendar: Calendar) -> String {
        var style = style
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date.formatted(style)
    }

    /// It has a time, so it sits at that time on the calendar (📅 on the tag).
    static func isTimed(_ item: Item) -> Bool {
        item.timePrecision == .exact && item.startAt != nil
    }
}
