import Foundation

/// Picks a time for a to-do that doesn't have one, so it lands on my schedule
/// instead of a list I forget about. Pure logic, unit-tested.
///
/// - "Laundry saturday" → the first free stretch that Saturday.
/// - "Dishes tonight" → the first free stretch this evening.
/// - "Laundry this weekend" → the first free stretch Saturday or Sunday.
/// - A must-do with no date ("renew my passport") → the first free stretch in the next week.
/// - Maybes with no date stay unscheduled: that's the Someday pile.
///
/// Busy = plans and to-dos with a clock time, plans for a part of the day,
/// and locked trips (all day). Day-only plans don't block anything.
enum Slotting {
    /// Minutes after midnight.
    struct Window: Equatable {
        var start: Int
        var end: Int
    }

    /// The hours wait. puts to-dos in when I didn't say when.
    static let day = Window(start: 9 * 60, end: 21 * 60 + 30)
    static let defaultMinutes = 30
    static let step = 15
    /// Never put something in the next few minutes: time to see it first.
    static let lead: TimeInterval = 10 * 60
    /// How far ahead an undated must-do may go.
    static let searchDays = 7

    static func window(for part: PartOfDay?) -> Window {
        switch part {
        case .morning: return Window(start: 8 * 60, end: 12 * 60)
        case .afternoon: return Window(start: 12 * 60, end: 17 * 60)
        case .evening: return Window(start: 17 * 60, end: 21 * 60 + 30)
        case .night: return Window(start: 20 * 60, end: 23 * 60)
        case nil: return day
        }
    }

    /// Whether wait. should pick a time for this: an open to-do without a clock time
    /// that has a day, or is a must.
    static func needsTime(_ item: Item) -> Bool {
        // Something with a deadline gets work sessions instead (see Deadlines).
        guard item.kind == .task, item.status == .open, item.deletedAt == nil, item.dueAt == nil else { return false }
        switch item.timePrecision {
        case .exact: return false
        case .day, .partOfDay, .range: return item.startAt != nil
        case .none: return item.importance == .must
        }
    }

    /// The same to-do with a time picked, or nil when there's no free stretch
    /// (or it doesn't need one).
    /// `within`: the days to look at for a to-do with no day (or whose day passed), for
    /// "Roughly when?" in Find times. Nil: the next 7 days.
    static func scheduled(
        _ item: Item, minutes: Int? = nil, among items: [Item], hours: Window = day, within: [Date]? = nil,
        now: Date, calendar: Calendar
    ) -> Item? {
        guard needsTime(item) else { return nil }
        let length = min(max(minutes ?? defaultMinutes, 5), 240)
        let today = calendar.startOfDay(for: now)
        let week = within ?? (0..<searchDays).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }

        var days: [Date] = []
        var window = hours
        if item.timePrecision == .none {
            days = week
        } else if let span = item.daySpan(in: calendar) {
            if span.last < today {
                // Its day passed: find the next free stretch from today.
                days = week
            } else {
                var current = max(span.first, today)
                while current <= span.last {
                    days.append(current)
                    guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
                    current = next
                }
                if item.timePrecision == .partOfDay { window = self.window(for: item.partOfDay) }
            }
        }

        let busy = busyTimes(items.filter { $0.id != item.id }, calendar: calendar)
        // Find times: if its own day has no room left ("this afternoon" when it's already
        // 5 PM), go where "Roughly when?" says, any time of day.
        var tries = days.map { (day: $0, window: window) }
        if let within { tries += within.filter { !days.contains($0) || window != hours }.map { ($0, hours) } }
        for (candidateDay, window) in tries {
            guard let start = firstFree(on: candidateDay, window: window, minutes: length, busy: busy,
                                        now: now, calendar: calendar) else { continue }
            var out = item
            out.timePrecision = .exact
            out.startAt = start
            out.endAt = start.addingTimeInterval(TimeInterval(length * 60))
            out.partOfDay = nil
            out.resurfaceCount = 0
            out.nextCheckAt = nil
            return out
        }
        return nil
    }

    /// Several at once (one capture, or "find times" on Home). Each one picked
    /// counts as busy for the next. Returns only the ones that got a time.
    static func scheduleAll(
        _ todo: [(item: Item, minutes: Int?)], among items: [Item], hours: Window = day, within: [Date]? = nil,
        now: Date, calendar: Calendar
    ) -> [Item] {
        var schedule = items
        var out: [Item] = []
        for entry in todo {
            guard let picked = scheduled(
                entry.item, minutes: entry.minutes, among: schedule, hours: hours, within: within,
                now: now, calendar: calendar)
            else { continue }
            schedule.removeAll { $0.id == picked.id }
            schedule.append(picked)
            out.append(picked)
        }
        return out
    }

    // MARK: - Options

    /// Up to `count` free starts across `days`: one per day first (so there's a real
    /// choice), then later on the same days. Goes around everything busy.
    static func options(
        minutes: Int, days: [Date], window: Window, among items: [Item], count: Int = 3,
        except: [Date] = [], now: Date, calendar: Calendar
    ) -> [Date] {
        let length = min(max(minutes, 5), 480)
        var busy = busyTimes(items, calendar: calendar)
        // Taken (or already offered) starts, padded so the options aren't back to back.
        func take(_ start: Date) {
            busy.append(Busy(start: start.addingTimeInterval(-30 * 60),
                             end: start.addingTimeInterval(TimeInterval(length * 60 + 90 * 60))))
        }
        except.forEach(take)
        var found: [Date] = []
        for _ in 0..<2 {
            for day in days where found.count < count {
                guard let start = firstFree(on: day, window: window, minutes: length, busy: busy, now: now, calendar: calendar)
                else { continue }
                found.append(start)
                take(start)
            }
        }
        return found.sorted()
    }

    /// Other times a to-do wait. just placed could go, on the days it was looking at.
    static func alternatives(
        for original: Item, picked: Date, minutes: Int?, among items: [Item], hours: Window = day,
        now: Date, calendar: Calendar
    ) -> [Date] {
        let (days, window) = searchDays(for: original, hours: hours, now: now, calendar: calendar)
        return options(minutes: minutes ?? defaultMinutes, days: days, window: window,
                       among: items.filter { $0.id != original.id }, count: 2, except: [picked],
                       now: now, calendar: calendar)
    }

    /// The days (and hours) a to-do without a time could go.
    static func searchDays(for item: Item, hours: Window, now: Date, calendar: Calendar) -> (days: [Date], window: Window) {
        let today = calendar.startOfDay(for: now)
        let week = (0..<searchDays).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        guard item.timePrecision != .none, let span = item.daySpan(in: calendar), span.last >= today else {
            return (week, hours)
        }
        var days: [Date] = []
        var current = max(span.first, today)
        while current <= span.last {
            days.append(current)
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return (days, item.timePrecision == .partOfDay ? window(for: item.partOfDay) : hours)
    }

    // MARK: - Pieces

    struct Busy: Equatable {
        var start: Date
        var end: Date
    }

    static func busyTimes(_ items: [Item], calendar: Calendar) -> [Busy] {
        var out: [Busy] = []
        for item in items where item.deletedAt == nil && (item.status == .open || item.status == .waiting) {
            guard let start = item.startAt else { continue }
            switch item.timePrecision {
            case .exact:
                let fallback: TimeInterval = item.kind == .plan ? 60 * 60 : TimeInterval(defaultMinutes * 60)
                let end = item.endAt.flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(fallback)
                out.append(Busy(start: start, end: end))
            case .partOfDay where item.kind == .plan:
                let day = calendar.startOfDay(for: start)
                let part = window(for: item.partOfDay)
                out.append(Busy(start: day.addingTimeInterval(TimeInterval(part.start * 60)),
                                end: day.addingTimeInterval(TimeInterval(part.end * 60))))
            case .range where item.kind == .plan && item.firmness == .locked:
                guard let span = item.daySpan(in: calendar),
                      let end = calendar.date(byAdding: .day, value: 1, to: span.last) else { continue }
                out.append(Busy(start: span.first, end: end))
            default:
                continue
            }
        }
        return out
    }

    /// The earliest start on that day, on a quarter hour, that fits without touching anything busy.
    static func firstFree(
        on day: Date, window: Window, minutes: Int, busy: [Busy], now: Date, calendar: Calendar
    ) -> Date? {
        let dayStart = calendar.startOfDay(for: day)
        guard let windowStart = calendar.date(byAdding: .minute, value: window.start, to: dayStart),
              let windowEnd = calendar.date(byAdding: .minute, value: window.end, to: dayStart) else { return nil }
        var start = max(windowStart, roundedUp(now.addingTimeInterval(lead), calendar: calendar))
        let length = TimeInterval(minutes * 60)

        while start.addingTimeInterval(length) <= windowEnd {
            let end = start.addingTimeInterval(length)
            if let clash = busy.filter({ $0.start < end && $0.end > start }).max(by: { $0.end < $1.end }) {
                start = roundedUp(clash.end, calendar: calendar)  // jump past it
            } else {
                return start
            }
        }
        return nil
    }

    /// Up to the next quarter hour (exact quarters stay).
    static func roundedUp(_ date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard let wholeMinute = calendar.date(from: parts) else { return date }
        let past = (parts.minute ?? 0) % step
        if past == 0 && wholeMinute == date { return date }
        return wholeMinute.addingTimeInterval(TimeInterval((step - past) * 60))
    }
}
