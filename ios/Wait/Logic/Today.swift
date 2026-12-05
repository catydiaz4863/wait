import Foundation

/// The top of Home: greeting, how the day's going, what's next, and today as a
/// timeline with a "now" line. Pure logic, unit-tested.
enum Today {
    // MARK: Greeting

    static func greeting(at now: Date, calendar: Calendar) -> String {
        switch calendar.component(.hour, from: now) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Hey, night owl"
        }
    }

    /// "2 plans and 3 to-dos today", "Just one plan today", "Nothing on today".
    static func summary(_ agenda: Agenda) -> String {
        let plans = agenda.today.filter { $0.kind == .plan }.count
        let others = agenda.today.count - plans
        func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }
        switch (plans, others) {
        case (0, 0): return agenda.doneToday.isEmpty ? "Nothing on today" : "All done for today"
        case (_, 0): return count(plans, "plan", "plans") + " today"
        case (0, _): return count(others, "thing to do", "things to do") + " today"
        default: return count(plans, "plan", "plans") + " and " + count(others, "thing to do", "things to do")
        }
    }

    // MARK: Progress

    struct Progress: Equatable {
        let done: Int
        let total: Int

        var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
        var label: String { "\(done) of \(total) done" }
    }

    /// Done today out of everything on today. Nil on an empty day.
    static func progress(_ agenda: Agenda) -> Progress? {
        let total = agenda.today.count + agenda.doneToday.count
        return total == 0 ? nil : Progress(done: agenda.doneToday.count, total: total)
    }

    // MARK: Timeline

    enum Row: Identifiable, Equatable {
        case item(Item, past: Bool)
        case now

        var id: String {
            switch self {
            case .item(let item, _): return item.id
            case .now: return "now"
            }
        }
    }

    /// When a scheduled thing is over: its end, else an hour (plans) or 30 min
    /// (to-dos) after it starts; a part of day at that part's end. Nil = all day.
    static func endsAt(_ item: Item, calendar: Calendar) -> Date? {
        guard let start = item.startAt else { return nil }
        switch item.timePrecision {
        case .exact:
            return item.endAt ?? start.addingTimeInterval(item.kind == .plan ? 3600 : 1800)
        case .partOfDay:
            let window = Slotting.window(for: item.partOfDay)
            return calendar.startOfDay(for: start).addingTimeInterval(TimeInterval(window.end * 60))
        case .day, .range, .none:
            return nil
        }
    }

    /// Today's schedule with a "now" line between what's over and what's still to come.
    static func timeline(_ schedule: [Item], now: Date, calendar: Calendar) -> [Row] {
        guard !schedule.isEmpty else { return [] }
        var rows: [Row] = []
        var placedNow = false
        for item in schedule {
            let past = endsAt(item, calendar: calendar).map { $0 <= now } ?? false
            if !placedNow && !past && item.sortDate(in: calendar) > now {
                rows.append(.now)
                placedNow = true
            }
            rows.append(.item(item, past: past))
        }
        if !placedNow { rows.append(.now) }
        return rows
    }

    // MARK: Up next

    /// The next thing with a clock time, in the next 12 hours.
    static func next(_ items: [Item], now: Date) -> Item? {
        let horizon = now.addingTimeInterval(12 * 3600)
        return items
            .filter { item in
                guard item.status == .open || item.status == .waiting, item.deletedAt == nil,
                      item.timePrecision == .exact, let start = item.startAt else { return false }
                return start > now && start <= horizon
            }
            .min { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
    }

    /// "in 25 min", "in 2 h 10 min", "at 7:30 PM" (more than 3 hours away).
    static func countdown(to start: Date, now: Date) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 1 { return "now" }
        if minutes < 60 { return "in \(minutes) min" }
        if minutes <= 180 {
            let hours = minutes / 60, rest = minutes % 60
            return rest == 0 ? "in \(hours) h" : "in \(hours) h \(rest) min"
        }
        return "at " + start.formatted(date: .omitted, time: .shortened)
    }
}
