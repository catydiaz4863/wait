import Foundation

/// "Share when I'm free": the busy times friends I picked can see (only start and end,
/// never what or where), and the times we're both free. Off until I turn it on.
/// Only ever shown on a friend's own page and in Ideas, never in my Calendar tab.
/// See backend/src/freetime.ts.
enum FreeTime {
    /// How far ahead: the coming week.
    static let days = 7
    /// Free time counts between these hours.
    static let fromHour = 8
    static let toHour = 22
    /// Shorter gaps than this aren't worth asking someone to hang out.
    static let minimumMinutes = 60

    /// My own switch for the whole thing (who sees it lives on the server, per friend).
    static let onKey = "freeTime.on"
    /// Off by default: my calendar events count as busy only if I say so.
    static let countsCalendarKey = "freeTime.countsCalendar"
    /// On a friend's week: lay my own busy times over theirs.
    static let compareKey = "freeTime.compare"

    struct Block: Equatable, Hashable, Identifiable {
        var start: Date
        var end: Date
        var id: Date { start }
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    /// My busy times for the coming week, merged: plans and timed to-dos, plus whatever
    /// else is passed in (work hours, calendar events I chose to count).
    static func busy(_ items: [Item], now: Date, calendar: Calendar) -> [Block] {
        let to = now.addingTimeInterval(TimeInterval(days * 24 * 3600))
        let blocks = Slotting.busyTimes(items, calendar: calendar).compactMap { busy -> Block? in
            let start = max(busy.start, now), end = min(busy.end, to)
            return end > start ? Block(start: start, end: end) : nil
        }
        return merged(blocks)
    }

    /// Sorted, with overlapping and touching ones joined.
    static func merged(_ blocks: [Block]) -> [Block] {
        var out: [Block] = []
        for block in blocks.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, block.start <= last.end {
                out[out.count - 1].end = max(last.end, block.end)
            } else {
                out.append(block)
            }
        }
        return out
    }

    /// [[start, end], …] in whole seconds, as the server keeps them.
    static func wire(_ blocks: [Block]) -> [[Int]] {
        blocks.map { [Int($0.start.timeIntervalSince1970.rounded(.down)), Int($0.end.timeIntervalSince1970.rounded(.up))] }
    }

    static func blocks(_ wire: [[Int]]) -> [Block] {
        merged(wire.compactMap { pair in
            guard pair.count == 2, pair[1] > pair[0] else { return nil }
            return Block(start: Date(timeIntervalSince1970: TimeInterval(pair[0])),
                         end: Date(timeIntervalSince1970: TimeInterval(pair[1])))
        })
    }

    /// Open stretches of an hour or more, 8 AM – 10 PM, over the coming week.
    static func free(busy: [Block], now: Date, calendar: Calendar, minimum: Int = minimumMinutes) -> [Block] {
        let busy = merged(busy)
        let today = calendar.startOfDay(for: now)
        let length = TimeInterval(minimum * 60)
        var out: [Block] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let open = calendar.date(bySettingHour: fromHour, minute: 0, second: 0, of: day),
                  let close = calendar.date(bySettingHour: toHour, minute: 0, second: 0, of: day) else { continue }
            var cursor = max(open, roundedUp(now, calendar: calendar))
            for block in busy where block.end > cursor && block.start < close {
                if block.start.timeIntervalSince(cursor) >= length { out.append(Block(start: cursor, end: block.start)) }
                cursor = max(cursor, block.end)
            }
            if close.timeIntervalSince(cursor) >= length { out.append(Block(start: cursor, end: close)) }
        }
        return out
    }

    /// When neither of us is busy.
    static func bothFree(mine: [Block], theirs: [Block], now: Date, calendar: Calendar) -> [Block] {
        free(busy: mine + theirs, now: now, calendar: calendar)
    }

    /// The part of their free time inside a stretch of mine, if it's long enough.
    static func overlap(of theirs: [Block], with start: Date, _ end: Date, now: Date, calendar: Calendar) -> Block? {
        free(busy: theirs, now: now, calendar: calendar)
            .compactMap { block -> Block? in
                let s = max(block.start, start), e = min(block.end, end)
                return e.timeIntervalSince(s) >= TimeInterval(minimumMinutes * 60) ? Block(start: s, end: e) : nil
            }
            .max { $0.minutes < $1.minutes }
    }

    /// The next half hour, so a free stretch never starts at 2:07.
    static func roundedUp(_ date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.minute, .second, .nanosecond], from: date)
        let past = TimeInterval((parts.minute ?? 0) % 30 * 60 + (parts.second ?? 0)) + Double(parts.nanosecond ?? 0) / 1e9
        return past < 0.001 ? date : date.addingTimeInterval(30 * 60 - past)
    }

    // MARK: - Words

    /// "2 – 6 PM", "11 AM – 1 PM", "6:30 – 8 PM".
    static func range(_ block: Block, calendar: Calendar, locale: Locale = .current) -> String {
        func time(_ date: Date, period: Bool) -> String {
            let minute = calendar.component(.minute, from: date)
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            let base = DateFormatter.dateFormat(fromTemplate: minute == 0 ? "j" : "jmm", options: 0, locale: locale) ?? "h a"
            formatter.dateFormat = period ? base
                : base.replacingOccurrences(of: "a", with: "").trimmingCharacters(in: .whitespaces)
            // iOS puts a narrow no-break space before "PM": a plain one reads the same.
            return formatter.string(from: date)
                .replacingOccurrences(of: "\u{202F}", with: " ")
                .replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        let samePeriod = (calendar.component(.hour, from: block.start) < 12) == (calendar.component(.hour, from: block.end) < 12)
        return time(block.start, period: !samePeriod) + " – " + time(block.end, period: true)
    }

    /// "Today", "Tomorrow", or "Sat".
    static func day(_ date: Date, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter.string(from: date)
    }

    /// 🥂 weekend, 🍝 evening, ☕️ otherwise.
    static func emoji(_ block: Block, calendar: Calendar) -> String {
        if calendar.isDateInWeekend(block.start) { return "🥂" }
        return calendar.component(.hour, from: block.start) >= 17 ? "🍝" : "☕️"
    }

    /// The plan "Ask" makes: up to two hours at the start of the free stretch.
    static func hangOut(with name: String, in block: Block) -> Item {
        var item = Item(title: "Hang out with \(name)")
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = block.start
        item.endAt = min(block.end, block.start.addingTimeInterval(2 * 3600))
        item.people = [name]
        return item
    }
}
