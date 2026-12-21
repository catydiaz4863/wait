import Foundation

/// Lays out days for the Week and 3-Day timelines and the Agenda. Pure logic,
/// unit-tested; the views only draw it.
enum CalendarLayout {
    /// A timed thing on a day's timeline, in minutes after midnight.
    struct Block: Identifiable, Equatable {
        let item: Item
        let start: Int
        let end: Int
        /// Side-by-side columns when things overlap: this one's column, of `columns`.
        var column = 0
        var columns = 1
        /// No clock time: placed where it probably goes ("Evening", "No time yet"),
        /// drawn softer, so it's on the timeline without pretending to a time.
        var softLabel: String?

        var id: String { item.id }
    }

    struct Day: Equatable {
        let date: Date
        /// Spans more than one day (a trip, "this weekend"). Shown in a strip on top.
        var allDay: [Item] = []
        var blocks: [Block] = []
    }

    /// The days a view shows: `count` days starting at `start` (midnight).
    static func days(from start: Date, count: Int, calendar: Calendar) -> [Date] {
        let first = calendar.startOfDay(for: start)
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    /// The first day of the week containing `date`, in my calendar's week.
    static func weekStart(for date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// Goes in the strip on top: things that span days, all-day events from the phone's
    /// calendar (a birthday, a holiday), and to-dos with a day but no time (49.4: at the
    /// top of their day, never at a made-up 9 AM). My own plans with no time stay in the day.
    static func isAllDay(_ item: Item) -> Bool {
        item.timePrecision == .range || (item.timePrecision == .day && (CalendarMirror.isEvent(item) || isDayTodo(item)))
    }

    /// A to-do on a day, with no time.
    static func isDayTodo(_ item: Item) -> Bool {
        item.kind == .task && item.timePrecision == .day
    }

    /// `untimedAt`: where things with a day but no time go (minutes after midnight).
    static func layout(_ items: [Item], on date: Date, calendar: Calendar, untimedAt: Int = 9 * 60) -> Day {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return Day(date: dayStart) }
        var day = Day(date: dayStart)
        var blocks: [Block] = []

        for item in items where item.showsOnCalendar {
            guard let span = item.daySpan(in: calendar), span.first <= dayStart, span.last >= dayStart else { continue }
            if isAllDay(item) {
                day.allDay.append(item)
                continue
            }
            switch item.timePrecision {
            case .range:
                day.allDay.append(item)
                continue
            case .partOfDay:
                // An hour at the start of that part of the day, labeled with it.
                let window = Slotting.window(for: item.partOfDay)
                blocks.append(Block(item: item, start: window.start, end: min(window.start + 60, 24 * 60),
                                    softLabel: (item.partOfDay ?? .evening).label))
                continue
            case .day, .none:
                blocks.append(Block(item: item, start: untimedAt, end: untimedAt + 60, softLabel: "No time yet"))
                continue
            case .exact:
                break
            }
            guard let start = item.startAt else { continue }
            let fallback: TimeInterval = item.kind == .plan ? 60 * 60 : 30 * 60
            let end = item.endAt.flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(fallback)
            let from = max(start, dayStart), to = min(end, dayEnd)
            let startMinute = Int(from.timeIntervalSince(dayStart) / 60)
            // At least 20 minutes tall so a quick thing is still tappable.
            let endMinute = min(max(Int(to.timeIntervalSince(dayStart) / 60), startMinute + 20), 24 * 60)
            blocks.append(Block(item: item, start: startMinute, end: endMinute))
        }

        day.allDay.sort { a, b in
            if (a.kind == .plan) != (b.kind == .plan) { return a.kind == .plan }
            return a.sortDate(in: calendar) < b.sortDate(in: calendar)
        }
        day.blocks = columns(blocks)
        return day
    }

    /// Overlapping blocks share the width: each cluster of overlaps gets as many
    /// columns as it needs, and each block takes the first free one.
    static func columns(_ blocks: [Block]) -> [Block] {
        let sorted = blocks.sorted { ($0.start, -$0.end, $0.item.title) < ($1.start, -$1.end, $1.item.title) }
        var out: [Block] = []
        var cluster: [Block] = []
        var clusterEnd = -1

        func flush() {
            let count = (cluster.map(\.column).max() ?? 0) + 1
            out += cluster.map { block in
                var placed = block
                placed.columns = count
                return placed
            }
            cluster = []
        }

        for block in sorted {
            if block.start >= clusterEnd { flush() }
            var placed = block
            // First column whose last block has ended.
            var column = 0
            while cluster.contains(where: { $0.column == column && $0.end > block.start }) { column += 1 }
            placed.column = column
            cluster.append(placed)
            clusterEnd = max(clusterEnd, block.end)
        }
        flush()
        return out
    }

    struct AgendaDay: Identifiable {
        let day: Date
        let items: [Item]

        var id: Date { day }
    }

    /// The Agenda: each day from `start` with something on it, for `days` days.
    static func agenda(_ items: [Item], from start: Date, days count: Int, calendar: Calendar) -> [AgendaDay] {
        let first = calendar.startOfDay(for: start)
        guard let last = calendar.date(byAdding: .day, value: count - 1, to: first) else { return [] }
        var byDay: [Date: [Item]] = [:]
        for item in items where item.showsOnCalendar {
            guard let span = item.daySpan(in: calendar), span.last >= first, span.first <= last else { continue }
            var day = max(span.first, first)
            while day <= min(span.last, last) {
                byDay[day, default: []].append(item)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return byDay.keys.sorted().map { day in
            AgendaDay(day: day, items: byDay[day]!.sorted { $0.sortDate(in: calendar) < $1.sortDate(in: calendar) })
        }
    }
}

/// "My hours" on the Week and 3 Day timeline: the part of the day I care about,
/// fitted to the screen (9 AM–5 PM), with the rest a scroll away.
struct MyHours: Equatable {
    /// Whole hours, 0-24, start before end.
    var start: Int
    var end: Int

    static let standard = MyHours(start: 9, end: 17)
    /// The least that's worth fitting: any smaller and the blocks get huge.
    static let shortest = 3

    var label: String { "\(Rhythm.clock(start * 60)) – \(Rhythm.clock(end * 60))" }

    /// Whole hours, at least `shortest` long, inside the day.
    static func clamped(start: Int, end: Int) -> MyHours {
        var start = min(max(start, 0), 24 - shortest)
        var end = min(max(end, 0), 24)
        if end - start < shortest { end = min(start + shortest, 24); start = end - shortest }
        return MyHours(start: start, end: end)
    }

    /// From my work or school hours: earliest start to latest end (overnight shifts
    /// don't count, they'd fill the day). 9-5 with none.
    static func from(_ schedules: [Schedule]) -> MyHours {
        var spans: [(Int, Int)] = []
        for schedule in schedules where schedule.deletedAt == nil {
            spans += schedule.week.map { ($0.start, $0.end) }
            spans += schedule.shifts.map { ($0.start, $0.end) }
            if let rotation = schedule.rotation { spans.append((rotation.start, rotation.end)) }
        }
        let daytime = spans.filter { $0.1 > $0.0 }
        guard let first = daytime.map(\.0).min(), let last = daytime.map(\.1).max() else { return standard }
        return clamped(start: first / 60, end: (last + 59) / 60)
    }

    /// How tall an hour is so these hours fill `height`.
    func hourHeight(fitting height: CGFloat) -> CGFloat {
        height / CGFloat(max(end - start, 1))
    }
}
