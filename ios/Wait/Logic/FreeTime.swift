import Foundation

/// Seeing time with friends (mock section 40): the busy times friends see of me, and
/// the times we're both free. Friends see free and busy by default; each person picks
/// per friend (Level) or turns it all off. Shown in Calendar's "👥 See with…", on a
/// friend's page, in Ideas and in chat. To-dos, lists and habits are never named.
/// See backend/src/freetime.ts.
enum FreeTime {
    /// How far ahead: the coming week.
    static let days = 7
    /// Free time counts between these hours.
    static let fromHour = 8
    static let toHour = 22
    /// Shorter gaps than this aren't worth asking someone to hang out.
    static let minimumMinutes = 60

    /// On by default: my phone calendar's events count as busy (only the times leave the phone).
    static let countsCalendarKey = "freeTime.calendarCounts"
    /// On a friend's week: lay my own busy times over theirs.
    static let compareKey = "freeTime.compare"

    /// What a friend sees of me.
    enum Level: String, Codable, CaseIterable, Identifiable, Comparable {
        case none, busy, work, all
        var id: String { rawValue }
        private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
        static func < (a: Level, b: Level) -> Bool { a.rank < b.rank }

        /// Settings and the friend question (40.6, 40.8).
        var title: String {
            switch self {
            case .none: "Nothing"
            case .busy: "Free and busy"
            case .work: "+ Work and school"
            case .all: "Everything"
            }
        }
        /// Shorter, for a row's value ("Work and school ›").
        var short: String {
            switch self {
            case .none: "Nothing"
            case .busy: "Free and busy"
            case .work: "Work and school"
            case .all: "Everything"
            }
        }
        var detail: String {
            switch self {
            case .none: "They can ask you later."
            case .busy: "Just when you're busy. No names."
            case .work: "Your shifts say “Work” or “School”."
            case .all: "Names of plans you made in wait."
            }
        }
        /// "wants to see your work schedule" (the ask, 40.7).
        var asking: String {
            switch self {
            case .none, .busy: "wants to see when you're free"
            case .work: "wants to see your work schedule"
            case .all: "wants to see your calendar"
            }
        }
    }

    /// What a busy time is, when the friend may know.
    enum Kind: Int, Codable, Equatable, Hashable {
        case busy = 0, work = 1, school = 2, plan = 3
    }

    struct Block: Equatable, Hashable, Identifiable {
        var start: Date
        var end: Date
        var kind: Kind = .busy
        /// Only on a plan made in wait., only for friends who see Everything.
        var title: String? = nil
        var id: String { "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)-\(kind.rawValue)" }
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
        var isPlain: Bool { kind == .busy && title == nil }

        /// "💼 Work", "🎓 School", "🍝 Dinner", or "Busy".
        var label: String {
            switch kind {
            case .work: return "💼 Work"
            case .school: return "🎓 School"
            case .plan: return title ?? "Busy"
            case .busy: return "Busy"
            }
        }

        /// Only what `level` may see.
        func shown(to level: Level) -> Block {
            switch level {
            case .all: return self
            case .work where kind == .work || kind == .school: return Block(start: start, end: end, kind: kind)
            default: return Block(start: start, end: end)
            }
        }
    }

    /// One block as the server keeps it: [start, end], [start, end, kind] or [start, end, kind, title].
    struct Wire: Codable, Equatable {
        var start: Int
        var end: Int
        var kind: Int?
        var title: String?

        init(start: Int, end: Int, kind: Int? = nil, title: String? = nil) {
            self.start = start
            self.end = end
            self.kind = kind
            self.title = title
        }

        init(from decoder: Decoder) throws {
            var box = try decoder.unkeyedContainer()
            start = try box.decode(Int.self)
            end = try box.decode(Int.self)
            kind = box.isAtEnd ? nil : try box.decode(Int.self)
            title = box.isAtEnd ? nil : try box.decode(String.self)
        }

        func encode(to encoder: Encoder) throws {
            var box = encoder.unkeyedContainer()
            try box.encode(start)
            try box.encode(end)
            if let kind { try box.encode(kind) }
            if let kind, kind == Kind.plan.rawValue, let title { try box.encode(title) }
        }

        /// For JSONSerialization (test mode).
        var json: [Any] { [start, end] + (kind.map { [$0] } ?? []) + (title.map { [$0] } ?? []) }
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

    /// Sorted; overlapping and touching plain busy times joined (labeled ones stay apart).
    static func merged(_ blocks: [Block]) -> [Block] {
        var out: [Block] = []
        for block in blocks.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let last = out.last, last.isPlain, block.isPlain, block.start <= last.end {
                out[out.count - 1].end = max(last.end, block.end)
            } else {
                out.append(block)
            }
        }
        return out
    }

    /// What goes to the server, kept to what `level` (the most anyone sees) allows.
    static func wire(_ blocks: [Block], level: Level = .busy) -> [Wire] {
        merged(blocks.map { $0.shown(to: level) }).map { block in
            Wire(start: Int(block.start.timeIntervalSince1970.rounded(.down)),
                 end: Int(block.end.timeIntervalSince1970.rounded(.up)),
                 kind: block.isPlain ? nil : block.kind.rawValue,
                 title: block.kind == .plan ? block.title : nil)
        }
    }

    static func blocks(_ wire: [Wire]) -> [Block] {
        merged(wire.compactMap { pair in
            guard pair.end > pair.start else { return nil }
            let kind = pair.kind.flatMap(Kind.init(rawValue:)) ?? .busy
            let title = kind == .plan ? pair.title?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            return Block(start: Date(timeIntervalSince1970: TimeInterval(pair.start)),
                         end: Date(timeIntervalSince1970: TimeInterval(pair.end)),
                         kind: kind, title: title?.isEmpty == true ? nil : title)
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
