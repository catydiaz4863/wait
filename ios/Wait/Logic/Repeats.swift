import Foundation

/// How something repeats: "every day", "every Tue & Thu", "every 2 weeks",
/// "the 1st of every month", "every year", optionally until a day.
struct RepeatRule: Codable, Equatable {
    enum Unit: String, Codable, CaseIterable {
        case day, week, month, year
    }

    var every: Int = 1
    var unit: Unit
    /// Weekly: which days, 1 = Sunday … 7 = Saturday. Nil or empty: the day it started on.
    var weekdays: [Int]?
    /// Monthly: the day of the month (29–31 land on the last day of shorter months).
    /// Nil: the day it started on.
    var monthDay: Int?
    /// None after this day.
    var until: Date?
    /// Days that are off ("not on Jan 7"), as "2027-01-07". Skipped or deleted one by one.
    var skips: [String]?

    init(every: Int = 1, unit: Unit, weekdays: [Int]? = nil, monthDay: Int? = nil, until: Date? = nil,
         skips: [String]? = nil) {
        self.every = every
        self.unit = unit
        self.weekdays = weekdays
        self.monthDay = monthDay
        self.until = until
        self.skips = skips
    }
}

/// Repeating things. Only the next one is a real item; finishing or skipping it
/// makes the one after (`next(after:)`), a missed nice-to-have quietly moves on to
/// the next one (`caughtUp`), and the calendar shows the rest as read-only
/// copies (`projections`). Pure logic, unit-tested.
enum Repeats {
    // MARK: - Occurrences

    /// Calls `body` with each occurrence after `start`, in order, keeping its time of
    /// day, until `body` returns false or the rule ends.
    static func forEach(_ rule: RepeatRule, after start: Date, calendar: Calendar, _ body: (Date) -> Bool) {
        let every = max(rule.every, 1)
        let untilDay = rule.until.map { calendar.startOfDay(for: $0) }
        let skips = Set(rule.skips ?? [])
        let time = calendar.dateComponents([.hour, .minute, .second], from: start)
        func emit(_ date: Date) -> Bool {
            if let untilDay, calendar.startOfDay(for: date) > untilDay { return false }
            if !skips.isEmpty, skips.contains(Habits.dayKey(date, calendar: calendar)) { return true }
            return body(date)
        }
        func atStartTime(_ day: Date) -> Date {
            calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day)
                ?? day
        }

        let weekdays = Set((rule.weekdays ?? []).filter { (1...7).contains($0) })
        switch rule.unit {
        case .week where !weekdays.isEmpty:
            let startDay = calendar.startOfDay(for: start)
            let firstWeek = Habits.weekStart(start, calendar: calendar)
            for offset in 1...(366 * 20) {
                guard let day = calendar.date(byAdding: .day, value: offset, to: startDay) else { return }
                guard weekdays.contains(calendar.component(.weekday, from: day)) else { continue }
                let days = calendar.dateComponents(
                    [.day], from: firstWeek, to: Habits.weekStart(day, calendar: calendar)).day ?? 0
                guard (days / 7) % every == 0 else { continue }
                if !emit(atStartTime(day)) { return }
            }

        case .month:
            let anchorDay = rule.monthDay ?? calendar.component(.day, from: start)
            guard let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: start)) else {
                return
            }
            for step in 0...1200 {
                guard let month = calendar.date(byAdding: .month, value: step * every, to: firstOfMonth),
                      let length = calendar.range(of: .day, in: .month, for: month)?.count else { return }
                var parts = calendar.dateComponents([.year, .month], from: month)
                parts.day = min(max(anchorDay, 1), length)
                parts.hour = time.hour
                parts.minute = time.minute
                parts.second = time.second
                guard let date = calendar.date(from: parts) else { return }
                guard date > start else { continue }
                if !emit(date) { return }
            }

        case .day, .week, .year:
            let component: Calendar.Component = rule.unit == .day ? .day : rule.unit == .week ? .weekOfYear : .year
            for step in 1...10_000 {
                // Always counted from the start, so the 29th of February or a DST change never drifts.
                guard let date = calendar.date(byAdding: component, value: step * every, to: start) else { return }
                if !emit(date) { return }
            }
        }
    }

    /// The next `count` occurrences after `start`.
    static func upcoming(_ rule: RepeatRule, after start: Date, count: Int, calendar: Calendar) -> [Date] {
        var dates: [Date] = []
        guard count > 0 else { return dates }
        forEach(rule, after: start, calendar: calendar) { date in
            dates.append(date)
            return dates.count < count
        }
        return dates
    }

    // MARK: - Items

    /// The one after finishing or skipping `item`: the first occurrence on a day after
    /// both its own day and today (doing an overdue one today covers today too).
    /// A new item in the same series; nil when the series is over.
    static func next(after item: Item, now: Date, calendar: Calendar) -> Item? {
        guard let start = item.startAt else { return nil }
        let covered = max(calendar.startOfDay(for: start), calendar.startOfDay(for: now))
        guard let firstDay = calendar.date(byAdding: .day, value: 1, to: covered),
              let date = firstOccurrence(of: item, onOrAfter: firstDay, calendar: calendar) else { return nil }
        var next = moved(item, to: date)
        next.id = UUID().uuidString
        next.seriesId = item.seriesId ?? item.id
        next.status = item.kind == .loop ? .waiting : .open
        next.completedAt = nil
        next.createdAt = now
        next.updatedAt = now
        return next
    }

    /// A missed one nobody marked: the same item, moved to the next occurrence from
    /// today on. Nil when the series is over.
    static func caughtUp(_ item: Item, now: Date, calendar: Calendar) -> Item? {
        guard let date = firstOccurrence(of: item, onOrAfter: calendar.startOfDay(for: now), calendar: calendar)
        else { return nil }
        return moved(item, to: date)
    }

    /// Read-only copies of what's coming for the calendar, through `end`. Their ids
    /// are "<item id>~<time>"; see `isProjection` and `sourceId`.
    static func projections(_ items: [Item], through end: Date, calendar: Calendar, perItem: Int = 400) -> [Item] {
        var copies: [Item] = []
        for item in items {
            guard item.repeatRule != nil, item.deletedAt == nil, item.status == .open || item.status == .waiting,
                  let rule = item.repeatRule, let start = item.startAt, item.timePrecision != .none else { continue }
            var made = 0
            forEach(rule, after: start, calendar: calendar) { date in
                guard date <= end else { return false }
                var copy = moved(item, to: date)
                copy.id = "\(item.id)~\(Int(date.timeIntervalSince1970))"
                copy.seriesId = item.seriesId ?? item.id
                copy.nextCheckAt = nil
                copies.append(copy)
                made += 1
                return made < perItem
            }
        }
        return copies
    }

    static func isProjection(_ item: Item) -> Bool { item.id.contains("~") }

    /// The real item a calendar copy came from.
    static func sourceId(of item: Item) -> String {
        item.id.split(separator: "~").first.map(String.init) ?? item.id
    }

    // MARK: - One date of a series

    /// The series as it would be on `date` (one of its dates), for showing that date.
    static func occurrence(of item: Item, at date: Date) -> Item {
        moved(item, to: date)
    }

    /// `date` is the real item's own day, not a later one.
    static func isOwnDay(_ item: Item, _ date: Date, calendar: Calendar) -> Bool {
        guard let start = item.startAt else { return true }
        return calendar.isDate(start, inSameDayAs: date)
    }

    /// "Skip" or "Only this one" on a later date: that day is off, the rest stay.
    /// Days already behind the series are let go.
    static func skipping(_ item: Item, on date: Date, calendar: Calendar) -> Item {
        guard var rule = item.repeatRule else { return item }
        let first = item.startAt.map { Habits.dayKey($0, calendar: calendar) } ?? ""
        var keys = Set((rule.skips ?? []).filter { $0 >= first })
        keys.insert(Habits.dayKey(date, calendar: calendar))
        rule.skips = keys.sorted()
        var copy = item
        copy.repeatRule = rule
        return copy
    }

    /// "Bring Jan 7 back".
    static func bringingBack(_ item: Item, _ date: Date, calendar: Calendar) -> Item {
        guard var rule = item.repeatRule else { return item }
        let key = Habits.dayKey(date, calendar: calendar)
        let keys = (rule.skips ?? []).filter { $0 != key }
        rule.skips = keys.isEmpty ? nil : keys
        var copy = item
        copy.repeatRule = rule
        return copy
    }

    /// Days off from the real item's day on, in order.
    static func skippedDays(of item: Item, calendar: Calendar) -> [Date] {
        guard let keys = item.repeatRule?.skips, let start = item.startAt else { return [] }
        let first = calendar.startOfDay(for: start)
        return keys.compactMap { Habits.date(fromKey: $0, calendar: calendar) }.filter { $0 >= first }.sorted()
    }

    /// "Only this one" on the real item's own day: the same item on the next date.
    /// Nil when that was the last one.
    static func movedPast(_ item: Item, calendar: Calendar) -> Item? {
        guard let start = item.startAt,
              let firstDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start)),
              let date = firstOccurrence(of: item, onOrAfter: firstDay, calendar: calendar) else { return nil }
        return moved(item, to: date)
    }

    /// "This and all after" on a later date: the series ends the day before.
    static func ending(_ item: Item, before date: Date, calendar: Calendar) -> Item {
        guard var rule = item.repeatRule,
              let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: date))
        else { return item }
        rule.until = dayBefore
        var copy = item
        copy.repeatRule = rule
        return copy
    }

    /// The last date left before `date` (the real item's own date counts), for
    /// "Dec 31 is the last one". Nil when there's none.
    static func lastBefore(_ item: Item, _ date: Date, calendar: Calendar) -> Date? {
        guard let rule = item.repeatRule, let start = item.startAt else { return nil }
        let day = calendar.startOfDay(for: date)
        guard calendar.startOfDay(for: start) < day else { return nil }
        var last = start
        forEach(rule, after: start, calendar: calendar) { next in
            guard calendar.startOfDay(for: next) < day else { return false }
            last = next
            return true
        }
        return last
    }

    /// "Next day" on a later date: that date as a one-off the day after. Nil when
    /// the series is already on that day.
    static func dayAfter(_ item: Item, from date: Date, now: Date, calendar: Calendar) -> Item? {
        guard let start = item.startAt, let rule = item.repeatRule,
              let newDate = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
        var taken = false
        forEach(rule, after: start, calendar: calendar) { next in
            let day = calendar.startOfDay(for: next), target = calendar.startOfDay(for: newDate)
            if day == target { taken = true }
            return day < target
        }
        if taken { return nil }
        var single = moved(item, to: newDate)
        single.id = UUID().uuidString
        single.repeatRule = nil
        single.seriesId = nil
        single.status = item.kind == .loop ? .waiting : .open
        single.completedAt = nil
        single.createdAt = now
        single.updatedAt = now
        return single
    }

    private static func firstOccurrence(of item: Item, onOrAfter firstDay: Date, calendar: Calendar) -> Date? {
        guard let rule = item.repeatRule, let start = item.startAt, item.timePrecision != .none else { return nil }
        var found: Date?
        forEach(rule, after: start, calendar: calendar) { date in
            guard calendar.startOfDay(for: date) >= firstDay else { return true }
            found = date
            return false
        }
        return found
    }

    /// The same item on another occurrence, keeping how long it lasts.
    private static func moved(_ item: Item, to date: Date) -> Item {
        var copy = item
        if let start = item.startAt, let end = item.endAt {
            copy.endAt = date.addingTimeInterval(end.timeIntervalSince(start))
        }
        // "Discussion post every week, due Sunday": the due date moves with it.
        if let start = item.startAt, let due = item.dueAt {
            copy.dueAt = date.addingTimeInterval(due.timeIntervalSince(start))
        }
        copy.startAt = date
        copy.nextCheckAt = nil
        copy.resurfaceCount = 0
        return copy
    }

    // MARK: - Words

    /// "Every day", "Every Tue & Thu", "Every weekday", "Every 2 weeks on Mon",
    /// "Every month on the 1st", "Every year", plus " until Jun 1".
    static func describe(_ rule: RepeatRule, start: Date?, calendar: Calendar) -> String {
        let every = max(rule.every, 1)
        var text: String
        switch rule.unit {
        case .day:
            text = every == 1 ? "Every day" : "Every \(every) days"
        case .week:
            var days = (rule.weekdays ?? []).filter { (1...7).contains($0) }
            if days.isEmpty, let start { days = [calendar.component(.weekday, from: start)] }
            days = Array(Set(days)).sorted { weekdayOrder($0, calendar) < weekdayOrder($1, calendar) }
            let names = days.map { calendar.shortWeekdaySymbols[$0 - 1] }
            let list: String
            if days.count == 7 {
                list = "day"
            } else if Set(days) == [2, 3, 4, 5, 6] {
                list = "weekday"
            } else if names.count <= 2 {
                list = names.joined(separator: " & ")
            } else {
                list = names.joined(separator: ", ")
            }
            if every == 1 {
                text = names.isEmpty ? "Every week" : "Every \(list)"
            } else {
                text = "Every \(every) weeks" + (names.isEmpty ? "" : " on \(list)")
            }
        case .month:
            let day = rule.monthDay ?? start.map { calendar.component(.day, from: $0) }
            let on = day.map { " on the \(ordinal($0))" } ?? ""
            text = (every == 1 ? "Every month" : "Every \(every) months") + on
        case .year:
            text = every == 1 ? "Every year" : "Every \(every) years"
        }
        if let until = rule.until {
            let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar,
                                         timeZone: calendar.timeZone).month(.abbreviated).day()
            text += " until \(until.formatted(style))"
        }
        return text
    }

    /// "1st", "2nd", "3rd", "11th", "22nd".
    static func ordinal(_ n: Int) -> String {
        let tens = n % 100
        let suffix: String
        if (11...13).contains(tens) {
            suffix = "th"
        } else {
            switch n % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(n)\(suffix)"
    }

    /// Weekdays in the calendar's week order (Sunday first in the US).
    private static func weekdayOrder(_ weekday: Int, _ calendar: Calendar) -> Int {
        (weekday - calendar.firstWeekday + 7) % 7
    }
}
