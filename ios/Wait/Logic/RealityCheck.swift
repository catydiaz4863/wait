import Foundation

/// Calm "heads up" lines when I add or move something: it overlaps another plan,
/// it lands during a trip, the day is already packed, or I keep moving it.
/// Facts, never a block or a scolding; at most 2 at a time. Shown in the chat reply
/// and live in the editor. Pure logic, on the phone, no AI. Unit-tested.
enum RealityCheck {
    struct Note: Identifiable, Equatable {
        enum Kind: Int, Comparable {
            // Most useful first.
            case overlap, duringWork, duringTrip, keepsMoving, packedDay

            static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
        }

        /// Stable, so the same problem isn't said twice.
        let id: String
        let kind: Kind
        let text: String
        /// An overlap: the one I just added or moved, which one tap can move (31.4).
        var moveId: String? = nil
        /// An overlap: what it clashes with, "“Class” (1:00–3:00 PM)" (31.6).
        var clashWith: String? = nil

        var systemImage: String {
            switch kind {
            case .overlap: return "rectangle.on.rectangle"
            case .duringWork: return "briefcase"
            case .duringTrip: return "airplane"
            case .keepsMoving: return "arrow.triangle.2.circlepath"
            case .packedDay: return "calendar.badge.exclamationmark"
            }
        }
    }

    static let limit = 2
    /// A day counts as packed with this many things on it…
    static let packedCount = 6
    /// …or this share of my waking hours booked with timed things.
    static let packedShare = 0.75

    /// Notes about `changed` (what I just added or moved), checked against everything else.
    /// `moves`: how many times I've moved each item (see Patterns.moveCounts); only
    /// pass it for things I just moved.
    /// `schedules`: my work and school hours; a plan landing on them gets a heads-up,
    /// worded by how I plan (`planning`).
    static func notes(for changed: [Item], among items: [Item], moves: [String: Int] = [:],
                      hours: Slotting.Window, schedules: [Schedule] = [],
                      planning: SetupAnswers.Planning = .inBetween,
                      now: Date, calendar: Calendar) -> [Note] {
        let live = changed.filter(isLive)
        let changedIds = Set(live.map(\.id))
        let others = items.filter { isLive($0) && !changedIds.contains($0.id) }
        var notes: [Note] = []

        for item in live {
            // Overlaps: two timed things at once, when at least one is a plan.
            if let mine = interval(item, calendar: calendar) {
                for other in others + live where other.id != item.id {
                    guard item.kind == .plan || other.kind == .plan,
                          let theirs = interval(other, calendar: calendar),
                          mine.start < theirs.end && theirs.start < mine.end else { continue }
                    let pair = [item.id, other.id].sorted().joined(separator: "+")
                    notes.append(Note(
                        id: "overlap-\(pair)", kind: .overlap,
                        text: "\(quoted(item.title)) overlaps \(quoted(other.title)) "
                            + "(\(clock(theirs.start, calendar))–\(clock(theirs.end, calendar))).",
                        moveId: item.id,
                        clashWith: "\(quoted(other.title)) (\(clock(theirs.start, calendar))–\(clock(theirs.end, calendar)))"))
                }
            }

            // During work or school hours.
            if let block = duringSchedule(item, schedules: schedules, calendar: calendar) {
                let hours = "\(clock(block.start, calendar)) – \(clock(block.end, calendar))"
                notes.append(Note(
                    id: "work-\(item.id)-\(block.scheduleId)", kind: .duringWork,
                    text: planning == .messy
                        ? "\(quoted(item.title)) is during \(block.name) (\(hours))."
                        : "Heads up: you have \(block.name) then (\(hours)). Still want \(quoted(item.title)) then?"))
            }

            // During a trip (or any plan spanning days).
            if item.timePrecision != .range, let day = item.daySpan(in: calendar)?.first {
                for trip in others where trip.kind == .plan && trip.timePrecision == .range {
                    guard let span = trip.daySpan(in: calendar), span.first <= day, day <= span.last else { continue }
                    notes.append(Note(
                        id: "trip-\(item.id)-\(trip.id)", kind: .duringTrip,
                        text: "\(quoted(item.title)) is during \(quoted(trip.title)) "
                            + "(\(dayRange(span.first, span.last, calendar)))."))
                }
            }

            // Moved again and again.
            if let times = moves[item.id], times >= Patterns.movesToNotice {
                notes.append(Note(
                    id: "moved-\(item.id)", kind: .keepsMoving,
                    text: "You've moved \(quoted(item.title)) \(times) times now."))
            }

            // A packed day.
            if item.timePrecision != .range, let day = item.daySpan(in: calendar)?.first,
               let note = packed(day, items: others + live, hours: hours, now: now, calendar: calendar) {
                notes.append(note)
            }
        }

        var seen: Set<String> = []
        return notes
            .filter { seen.insert($0.id).inserted }
            .enumerated()
            .sorted { $0.element.kind != $1.element.kind ? $0.element.kind < $1.element.kind : $0.offset < $1.offset }
            .prefix(limit)
            .map { $0.element }
    }

    /// "Saturday is packed: about 9 h booked." / "Saturday already has 6 things on it."
    static func packed(_ day: Date, items: [Item], hours: Slotting.Window, now: Date, calendar: Calendar) -> Note? {
        let onDay = items.filter { item in
            guard isLive(item), item.timePrecision != .range, item.kind != .loop,
                  let span = item.daySpan(in: calendar) else { return false }
            return calendar.isDate(span.first, inSameDayAs: day)
        }
        let booked = onDay.compactMap { interval($0, calendar: calendar) }
            .reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
        let awake = Double(hours.end - hours.start)
        let name = dayName(day, now: now, calendar: calendar)
        let id = "packed-\(Int(calendar.startOfDay(for: day).timeIntervalSince1970))"
        if awake > 0, booked >= awake * packedShare {
            let hoursBooked = Int((booked / 60).rounded())
            return Note(id: id, kind: .packedDay, text: "\(name) is packed: about \(hoursBooked) h booked.")
        }
        if onDay.count >= packedCount {
            return Note(id: id, kind: .packedDay, text: "\(name) already has \(onDay.count) things on it.")
        }
        return nil
    }

    /// The work or school stretch a timed thing lands on, if any. Things that are
    /// themselves for that work or school (a shift meeting) don't count.
    static func duringSchedule(_ item: Item, schedules: [Schedule], calendar: Calendar) -> Schedules.Block? {
        guard !schedules.isEmpty, item.kind != .recurring, let span = interval(item, calendar: calendar) else { return nil }
        let blocks = Schedules.blocks(schedules, from: span.start, to: span.end, calendar: calendar)
        return blocks.first { block in
            block.area != item.area && block.start < span.end && span.start < block.end
        }
    }

    // MARK: - Helpers

    /// A clash, sorted in one tap: up to 3 free times for `item`, same length, the same
    /// day first, then the next day. Goes around everything else (and work hours).
    static func freeTimes(for item: Item, among items: [Item], hours: Slotting.Window,
                          now: Date, calendar: Calendar) -> [Date] {
        guard let span = interval(item, calendar: calendar) else { return [] }
        let minutes = Int(span.end.timeIntervalSince(span.start) / 60)
        let day = calendar.startOfDay(for: span.start)
        let days = [day, calendar.date(byAdding: .day, value: 1, to: day)].compactMap { $0 }
        return Slotting.options(minutes: minutes, days: days, window: hours,
                                among: items.filter { $0.id != item.id }, count: 3, now: now, calendar: calendar)
    }

    /// The same thing at another time, just as long.
    static func moved(_ item: Item, to start: Date, calendar: Calendar) -> Item {
        guard let span = interval(item, calendar: calendar) else { return item }
        var out = item
        out.startAt = start
        out.endAt = start.addingTimeInterval(span.end.timeIntervalSince(span.start))
        return out
    }

    private static func isLive(_ item: Item) -> Bool {
        (item.status == .open || item.status == .waiting) && item.deletedAt == nil
    }

    /// When a timed thing takes place: its end, else 1 h (plans) or 30 min (to-dos).
    static func interval(_ item: Item, calendar: Calendar) -> (start: Date, end: Date)? {
        guard item.timePrecision == .exact, let start = item.startAt,
              let end = Today.endsAt(item, calendar: calendar), end > start else { return nil }
        return (start, end)
    }

    private static func quoted(_ title: String) -> String { "\u{201C}\(title)\u{201D}" }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current,
                                        calendar: calendar, timeZone: calendar.timeZone))
    }

    private static func dayRange(_ first: Date, _ last: Date, _ calendar: Calendar) -> String {
        let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        if calendar.isDate(first, inSameDayAs: last) { return first.formatted(style) }
        return "\(first.formatted(style))–\(last.formatted(style))"
    }

    /// "Today", "Tomorrow", "Saturday" (this week), "Dec 20".
    static func dayName(_ day: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: day)).day ?? 0
        let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case 2..<7: return day.formatted(style.weekday(.wide))
        default: return day.formatted(style.month(.abbreviated).day())
        }
    }
}
