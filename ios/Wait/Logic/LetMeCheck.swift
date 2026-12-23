import Foundation

/// "Let me check" (56, brand Option A): someone asks "can you hang out Saturday?" and one
/// card shows what you'd stop to think about that day: work, plans, what's due, when
/// you're free. Then a ready answer to send. Pure logic, unit-tested. Nothing about the
/// day leaves the phone: only the answer you choose to send.
enum LetMeCheck {
    struct Line: Equatable, Identifiable {
        let emoji: String
        let title: String
        let detail: String?
        let sortKey: Date
        var id: String { "\(sortKey.timeIntervalSince1970)-\(title)" }
    }

    struct Day: Equatable {
        let date: Date
        let lines: [Line]
        /// Open stretches of an hour or more, 8 AM – 10 PM.
        let free: [FreeTime.Block]
        /// "Free after 3", "Free 3 – 7", "Busy all day", "Free all day".
        let headline: String
        var isFree: Bool { !free.isEmpty }
    }

    /// The days you can check: today and the coming week (what free times cover).
    static func days(now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<FreeTime.days).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// "Today", "Tomorrow", "Sat".
    static func chip(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        return weekday(day, calendar: calendar, style: "EEE")
    }

    static func weekday(_ day: Date, calendar: Calendar, style: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.dateFormat = style
        return formatter.string(from: day)
    }

    static func check(_ day: Date, items: [Item], schedules: [Schedule], phone: [Item],
                      now: Date, calendar: Calendar) -> Day {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
            return Day(date: start, lines: [], free: [], headline: "")
        }
        func onDay(_ date: Date?) -> Bool { date.map { $0 >= start && $0 < end } ?? false }
        var lines: [Line] = []

        // Work and school.
        for shift in Schedules.blocks(schedules, from: start, to: end, calendar: calendar) {
            let block = FreeTime.Block(start: shift.start, end: shift.end)
            lines.append(Line(emoji: shift.area == .school ? "🎓" : "💼",
                              title: "\(shift.area == .school ? "School" : "Work") \(FreeTime.range(block, calendar: calendar))",
                              detail: nil, sortKey: shift.start))
        }
        // Plans and timed things.
        for item in items where item.deletedAt == nil && item.status != .dropped && item.status != .done && onDay(item.startAt) {
            guard let at = item.startAt else { continue }
            let time = item.timePrecision == .exact ? " · " + clock(at, calendar: calendar) : ""
            lines.append(Line(emoji: item.kind == .plan ? "📅" : "⏰", title: item.title + time,
                              detail: item.kind == .plan ? "Plan" : nil, sortKey: at))
        }
        // What's due that day (without a time of its own).
        for item in items where item.deletedAt == nil && item.status == .open && item.startAt == nil && onDay(item.dueAt) {
            lines.append(Line(emoji: "✅", title: item.title, detail: "Due that day", sortKey: item.dueAt ?? start))
        }
        // Phone calendar: shown here only, on this phone.
        for event in phone where onDay(event.startAt) {
            guard let at = event.startAt else { continue }
            lines.append(Line(emoji: "🗓️", title: event.title + " · " + clock(at, calendar: calendar),
                              detail: "Your calendar", sortKey: at))
        }
        lines.sort { $0.sortKey < $1.sortKey }

        let busy = FreeTimeShare.busy(items: items, schedules: schedules, phone: phone, now: now, calendar: calendar)
        let free = FreeTime.free(busy: busy, now: now, calendar: calendar).filter { $0.start >= start && $0.start < end }
        return Day(date: start, lines: lines, free: free, headline: headline(free, day: start, now: now, calendar: calendar))
    }

    static func headline(_ free: [FreeTime.Block], day: Date, now: Date, calendar: Calendar) -> String {
        guard let first = free.first, let last = free.last else { return "Busy all day" }
        let opens = calendar.date(bySettingHour: FreeTime.fromHour, minute: 0, second: 0, of: day) ?? day
        let closes = calendar.date(bySettingHour: FreeTime.toHour, minute: 0, second: 0, of: day) ?? day
        let fromOpen = first.start <= max(opens, FreeTime.roundedUp(now, calendar: calendar))
        if free.count == 1, fromOpen, first.end >= closes { return "Free all day" }
        if free.count == 1, last.end >= closes { return "Free after \(hour(first.start, calendar: calendar))" }
        if free.count == 1 { return "Free \(FreeTime.range(first, calendar: calendar))" }
        return "Free \(free.count) times"
    }

    /// "7:30 PM".
    static func clock(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.timeStyle = .short
        return formatter.string(from: date).replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// "3" or "3:30".
    static func hour(_ date: Date, calendar: Calendar) -> String {
        let minute = calendar.component(.minute, from: date)
        var hour = calendar.component(.hour, from: date) % 12
        if hour == 0 { hour = 12 }
        return minute == 0 ? "\(hour)" : String(format: "%d:%02d", hour, minute)
    }

    // MARK: - Answers (only these leave the phone, and only if you send them)

    enum Answer: Equatable {
        case free(FreeTime.Block), maybe, cant, another(FreeTime.Block?)
    }

    /// "Saturday", "today", "tomorrow".
    static func dayWord(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return "tomorrow"
        }
        return weekday(day, calendar: calendar, style: "EEEE")
    }

    static func message(_ answer: Answer, day: Date, now: Date, calendar: Calendar) -> String {
        let word = dayWord(day, now: now, calendar: calendar)
        switch answer {
        case .free(let block):
            return "I'm free \(word) \(FreeTime.range(block, calendar: calendar))! 🙂"
        case .maybe:
            return "Maybe! Let me get back to you about \(word)."
        case .cant:
            return "Can't \(word), sorry!"
        case .another(let block?):
            let other = dayWord(block.start, now: now, calendar: calendar)
            return "Can't \(word), but I'm free \(other) \(FreeTime.range(block, calendar: calendar)). Does that work?"
        case .another(nil):
            return "Can't \(word). What other day works for you?"
        }
    }

    /// The next free stretch on another day, for "Suggest another time".
    static func nextOther(after day: Date, items: [Item], schedules: [Schedule], phone: [Item],
                          now: Date, calendar: Calendar) -> FreeTime.Block? {
        let busy = FreeTimeShare.busy(items: items, schedules: schedules, phone: phone, now: now, calendar: calendar)
        return FreeTime.free(busy: busy, now: now, calendar: calendar)
            .first { !calendar.isDate($0.start, inSameDayAs: day) && $0.start > now }
    }
}
