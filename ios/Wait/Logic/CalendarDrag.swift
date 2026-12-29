import Foundation

/// Moving and stretching things on the Week / 3-Day timeline: hold and drag to move,
/// drag a dot to change when it starts or ends, hold an empty spot and drag to draw
/// a new one. Everything snaps to 15 minutes. Pure logic, unit-tested.
enum CalendarDrag {
    static let snap = 15
    /// The shortest thing you can stretch or draw.
    static let shortest = 15
    static let dayMinutes = 24 * 60

    enum Edge { case start, end }

    /// K1: how many other people a move reaches. A shared plan I'm on moves for everyone
    /// who hasn't said no, so dragging it asks first. Only mine (or nobody else left): 0.
    static func peopleAffected(by share: Share?) -> Int {
        guard let share, share.kind == .event, share.isGoing else { return 0 }
        return share.others.filter { !$0.hasDeclined }.count
    }

    /// Minutes dragged, to the nearest 15.
    static func snapped(_ minutes: Double) -> Int {
        Int((minutes / Double(snap)).rounded()) * snap
    }

    /// Columns dragged sideways, to the nearest whole day.
    static func days(_ width: Double, columnWidth: Double) -> Int {
        guard columnWidth > 0 else { return 0 }
        return Int((width / columnWidth).rounded())
    }

    /// Where a block lands: its start, `days` and `minutes` later, kept inside the day
    /// it lands on (a 2-hour thing can't hang off midnight).
    static func landing(start: Int, length: Int, minutes: Int) -> Int {
        min(max(start + minutes, 0), dayMinutes - max(length, snap))
    }

    /// The item moved. `blockStart`/`blockEnd` are where it was drawn, in minutes after
    /// `day`'s midnight; one without a real time gets one now, where it was dropped.
    static func moved(_ item: Item, day: Date, blockStart: Int, blockEnd: Int, days: Int, minutes: Int,
                      calendar: Calendar) -> Item {
        let length = max(blockEnd - blockStart, snap)
        let landed = landing(start: blockStart, length: length, minutes: minutes)
        guard let newDay = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: day)),
              let start = calendar.date(byAdding: .minute, value: landed, to: newDay) else { return item }
        var copy = item
        let hadTime = item.timePrecision == .exact
        let keptLength = hadTime ? item.startAt.flatMap { s in item.endAt.map { $0.timeIntervalSince(s) } } : nil
        if let old = item.startAt, let due = item.dueAt {
            copy.dueAt = due.addingTimeInterval(start.timeIntervalSince(old))
        }
        copy.timePrecision = .exact
        copy.partOfDay = nil
        copy.startAt = start
        copy.endAt = keptLength.map { start.addingTimeInterval($0) }
        return copy
    }

    /// The item stretched from one edge, at least 15 minutes long and inside its day.
    /// Only for things with a real time.
    static func resized(_ item: Item, edge: Edge, blockStart: Int, blockEnd: Int, minutes: Int,
                        day: Date, calendar: Calendar) -> Item {
        guard item.timePrecision == .exact else { return item }
        var start = blockStart, end = blockEnd
        switch edge {
        case .start: start = min(max(blockStart + minutes, 0), blockEnd - shortest)
        case .end: end = max(min(blockEnd + minutes, dayMinutes), blockStart + shortest)
        }
        let midnight = calendar.startOfDay(for: day)
        var copy = item
        copy.startAt = calendar.date(byAdding: .minute, value: start, to: midnight)
        copy.endAt = calendar.date(byAdding: .minute, value: end, to: midnight)
        return copy
    }

    /// A drawn stretch, from where the finger went down to where it is, snapped and in order.
    static func drawn(from startMinute: Double, to endMinute: Double) -> (start: Int, end: Int) {
        let a = snappedDown(min(startMinute, endMinute))
        var b = snapped(max(startMinute, endMinute))
        if b - a < shortest { b = a + 60 }  // a tap-and-hold: an hour
        return (min(max(a, 0), dayMinutes - shortest), min(b, dayMinutes))
    }

    private static func snappedDown(_ minutes: Double) -> Int {
        Int((minutes / Double(snap)).rounded(.down)) * snap
    }

    // MARK: - Repeating things

    /// "All of them": the series moves. Weekdays and the day of the month move with it,
    /// so "every Wednesday" dragged to Thursday is every Thursday.
    static func movedSeries(_ item: Item, day: Date, blockStart: Int, blockEnd: Int, days: Int, minutes: Int,
                            calendar: Calendar) -> Item {
        var copy = moved(item, day: day, blockStart: blockStart, blockEnd: blockEnd, days: days, minutes: minutes,
                         calendar: calendar)
        guard var rule = item.repeatRule, days != 0 else { return copy }
        if let weekdays = rule.weekdays, !weekdays.isEmpty {
            rule.weekdays = weekdays.map { (($0 - 1 + days) % 7 + 7) % 7 + 1 }.sorted()
        }
        if rule.monthDay != nil, rule.unit == .month, let start = copy.startAt {
            rule.monthDay = calendar.component(.day, from: start)
        }
        if let until = rule.until {
            rule.until = calendar.date(byAdding: .day, value: days, to: until)
        }
        copy.repeatRule = rule
        return copy
    }

    /// "Just this one": a one-off copy at the new time (`moved`, with a new id), and the
    /// series itself stepped on to its next time (`series`, nil when that was the last).
    static func detached(_ item: Item, day: Date, blockStart: Int, blockEnd: Int, days: Int, minutes: Int,
                         now: Date, calendar: Calendar) -> (moved: Item, series: Item?) {
        var single = moved(item, day: day, blockStart: blockStart, blockEnd: blockEnd, days: days, minutes: minutes,
                           calendar: calendar)
        single.id = UUID().uuidString
        single.repeatRule = nil
        single.seriesId = nil
        single.createdAt = now
        single.updatedAt = now
        guard let start = item.startAt,
              let next = Repeats.next(after: item, now: start, calendar: calendar) else { return (single, nil) }
        var series = item
        series.startAt = next.startAt
        series.endAt = next.endAt
        series.dueAt = next.dueAt
        return (single, series)
    }
}
