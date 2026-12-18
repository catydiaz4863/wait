import Foundation

/// Chat with friends (40.5): "when does Angel work", "find a time for me and the crew".
/// The AI only passes the names on; everything here runs on the phone, from what each
/// friend shares with me. Pure, unit-tested.
enum FriendTimes {
    struct Who: Equatable {
        /// Share at least free and busy with me.
        var shown: [Friends.Friend] = []
        /// Friends who don't share with me (they can be asked).
        var notSharing: [Friends.Friend] = []
        /// Names that aren't a friend or a circle of mine.
        var unknown: [String] = []
        /// Picked through a circle: a group, so it may be an occasion.
        var circle = false
    }

    /// Names as said ("Angel", "the crew") → my friends. A circle counts when its name
    /// fits, with or without "the" or "my".
    static func resolve(_ names: [String], friends: [Friends.Friend], circles: [FriendCircle]) -> Who {
        var who = Who()
        var seen = Set<String>()
        func add(_ friend: Friends.Friend) {
            guard seen.insert(friend.id).inserted else { return }
            if friend.theirLevel == .none { who.notSharing.append(friend) } else { who.shown.append(friend) }
        }
        let live = circles.filter { $0.deletedAt == nil }
        for name in names {
            let key = circleKey(name)
            if !key.isEmpty, let circle = live.first(where: { circleKey($0.name) == key }) {
                who.circle = true
                for id in circle.members { if let friend = friends.first(where: { $0.id == id }) { add(friend) } }
            } else if let friend = Friends.friend(named: name, in: friends) {
                add(friend)
            } else {
                who.unknown.append(name)
            }
        }
        return who
    }

    private static func circleKey(_ name: String) -> String {
        var key = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["the ", "my "] where key.hasPrefix(prefix) { key.removeFirst(prefix.count) }
        return key.trimmingCharacters(in: .whitespaces)
    }

    /// Each day from `from` to `to`, inside the coming week (what friends share).
    static func days(from: Date?, to: Date?, now: Date, calendar: Calendar) -> [Date] {
        let week = SeeWith.days(from: now, calendar: calendar)
        let first = from.map { calendar.startOfDay(for: $0) } ?? week.first ?? now
        let last = to.map { calendar.startOfDay(for: $0) } ?? week.last ?? now
        return week.filter { $0 >= first && $0 <= last }
    }

    /// Times everyone is free those days, one per day first, at most `count`.
    static func together(
        busy: [FreeTime.Block], days: [Date], part: String, minutes: Int, now: Date, calendar: Calendar, count: Int = 3
    ) -> [FreeTime.Block] {
        var stretches = FreeTime.free(busy: busy, now: now, calendar: calendar, minimum: max(minutes, 30))
            .filter { stretch in days.contains { calendar.isDate(stretch.start, inSameDayAs: $0) } }
        if let part = PartOfDay(rawValue: part) {
            let window = Slotting.window(for: part)
            stretches = stretches.compactMap { stretch in
                let day = calendar.startOfDay(for: stretch.start)
                let start = max(stretch.start, day.addingTimeInterval(TimeInterval(window.start * 60)))
                let end = min(stretch.end, day.addingTimeInterval(TimeInterval(window.end * 60)))
                return end.timeIntervalSince(start) >= TimeInterval(max(minutes, 30) * 60) ? FreeTime.Block(start: start, end: end) : nil
            }
        }
        var firsts: [FreeTime.Block] = []
        var rest: [FreeTime.Block] = []
        for stretch in stretches {
            if firsts.contains(where: { calendar.isDate($0.start, inSameDayAs: stretch.start) }) {
                rest.append(stretch)
            } else {
                firsts.append(stretch)
            }
        }
        return Array((firsts + rest).prefix(count)).sorted { $0.start < $1.start }
    }

    /// One line a day: "Thu 8 AM – 2:30 PM", and "Off Sun, Mon" for days without work.
    struct WorkWeek: Equatable {
        struct Line: Equatable {
            var day: Date
            var text: String
        }
        var lines: [Line]
        var off: [Date]
    }

    static func work(_ blocks: [FreeTime.Block], days: [Date], calendar: Calendar) -> WorkWeek {
        var lines: [WorkWeek.Line] = []
        var off: [Date] = []
        for day in days {
            let shifts = blocks.filter { ($0.kind == .work || $0.kind == .school) && calendar.isDate($0.start, inSameDayAs: day) }
            if shifts.isEmpty {
                off.append(day)
            } else {
                lines.append(WorkWeek.Line(day: day, text: shifts.map { span($0.start, $0.end, calendar: calendar) }.joined(separator: ", ")))
            }
        }
        return WorkWeek(lines: lines, off: off)
    }

    /// "8 AM – 2:30 PM", "7 – 10 PM".
    static func span(_ start: Date, _ end: Date, calendar: Calendar) -> String {
        func clock(_ date: Date) -> (String, String) {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            let hour = parts.hour ?? 0, minute = parts.minute ?? 0
            let twelve = hour % 12 == 0 ? 12 : hour % 12
            return (minute == 0 ? "\(twelve)" : String(format: "%d:%02d", twelve, minute), hour < 12 ? "AM" : "PM")
        }
        let (a, am) = clock(start), (b, bm) = clock(end)
        return am == bm ? "\(a) – \(b) \(bm)" : "\(a) \(am) – \(b) \(bm)"
    }

    /// "Thu", or "Today" / "Tomorrow".
    static func dayName(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        return day.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated))
    }

    /// "Jordan doesn't share their time, so I couldn't check them."
    static func notSharingNote(_ names: [String]) -> String? {
        guard let last = names.last else { return nil }
        if names.count == 1 { return "\(last) doesn’t share their time, so I couldn’t check them." }
        return names.dropLast().joined(separator: ", ") + " and \(last) don’t share their time, so I couldn’t check them."
    }
}
