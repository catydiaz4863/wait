import Foundation

/// Things with a real due date (homework, a work project) and the work sessions that
/// get them done before it, so nothing starts two hours before midnight.
///
/// - The deadline item keeps its due date and stays undated (it's in "Due soon").
/// - Sessions are ordinary to-dos with a time ("Work on: Bio homework"), booked in
///   free time on the days before the due day, spread out when there's room, never
///   the due night itself unless there's no other day. I can move or skip any of them.
/// - Finishing (or dropping) the deadline drops the sessions still open.
///
/// Pure logic, unit-tested.
enum Deadlines {
    static let defaultMinutes = 60
    static let maxSessions = 4
    /// How far before the due date the first session may go.
    static let maxDaysBefore = 14

    /// "Work on: Bio homework"
    static func sessionTitle(for deadline: Item) -> String {
        "Work on: \(deadline.title)"
    }

    /// Work sessions for this deadline among my schedule (nothing booked yet).
    static func sessions(
        for deadline: Item, count: Int, minutes: Int = defaultMinutes, among items: [Item],
        hours: Slotting.Window = Slotting.day, now: Date, calendar: Calendar
    ) -> [Item] {
        guard let due = deadline.dueAt, due > now, count > 0 else { return [] }
        let wanted = min(count, maxSessions)
        let length = min(max(minutes, 15), 240)
        let today = calendar.startOfDay(for: now)
        let dueDay = calendar.startOfDay(for: due)

        // The days before the due day, from today on (at most two weeks back).
        let earliest = max(today, calendar.date(byAdding: .day, value: -maxDaysBefore, to: dueDay) ?? today)
        var days: [Date] = []
        var day = earliest
        while day < dueDay {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        // Due today: the time left before it is all there is.
        if days.isEmpty { days = [dueDay] }

        // Spread out: every other day when there's room, ending the day before it's due.
        let gap = days.count >= wanted * 2 ? 2 : 1
        var preferred: [Date] = []
        var index = days.count - 1
        while index >= 0 && preferred.count < wanted {
            preferred.insert(days[index], at: 0)
            index -= gap
        }
        let others = days.filter { !preferred.contains($0) }.reversed()

        var busy = Slotting.busyTimes(items, calendar: calendar)
        var booked: [Item] = []
        for candidate in preferred + Array(others) where booked.count < wanted {
            var window = hours
            if calendar.isDate(candidate, inSameDayAs: due) {
                // Finish before it's due.
                let minutesBeforeDue = calendar.dateComponents([.minute], from: candidate, to: due).minute ?? 0
                window.end = min(window.end, minutesBeforeDue)
            }
            guard let start = Slotting.firstFree(
                on: candidate, window: window, minutes: length, busy: busy, now: now, calendar: calendar)
            else { continue }
            var session = Item(title: sessionTitle(for: deadline))
            session.kind = .task
            session.importance = .must
            session.timePrecision = .exact
            session.startAt = start
            session.endAt = start.addingTimeInterval(TimeInterval(length * 60))
            session.area = deadline.area
            session.sessionFor = deadline.id
            session.createdAt = now
            session.updatedAt = now
            booked.append(session)
            busy.append(Slotting.Busy(start: start, end: session.endAt!))
        }
        return booked.sorted { ($0.startAt ?? now) < ($1.startAt ?? now) }
    }

    /// "Due Sun 11:59 PM", "Due today 5 PM", "Due tomorrow", "Was due Fri".
    static func label(_ due: Date, now: Date, calendar: Calendar) -> String {
        let hasTime = calendar.component(.hour, from: due) != 0 || calendar.component(.minute, from: due) != 0
        let time = hasTime ? " " + due.formatted(date: .omitted, time: .shortened) : ""
        if due < now { return "Was due " + day(due, now: now, calendar: calendar) + time }
        return "Due " + day(due, now: now, calendar: calendar) + time
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        var style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated)
        if abs(days) >= 7 { style = style.month(.abbreviated).day() }
        return date.formatted(style)
    }

    /// "in 3 hours", "in 4 days", "2 days late".
    static func countdown(to due: Date, now: Date, calendar: Calendar) -> String {
        let seconds = due.timeIntervalSince(now)
        if seconds < 0 {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: now)).day ?? 0
            return days <= 0 ? "late" : (days == 1 ? "1 day late" : "\(days) days late")
        }
        if seconds < 3600 { return "in \(max(1, Int(seconds / 60))) min" }
        if seconds < 36 * 3600 {
            let hours = Int((seconds / 3600).rounded())
            return hours == 1 ? "in 1 hour" : "in \(hours) hours"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        return "in \(days) days"
    }

    /// "Booked 2 work sessions for Bio quiz: Wed 7 PM, Fri 6 PM. Tap one to move it."
    static func bookedLine(_ sessions: [Item], deadline: Item?, now: Date, calendar: Calendar) -> String {
        let times = sessions.compactMap(\.startAt).sorted().map { start in
            day(start, now: now, calendar: calendar) + " " + start.formatted(date: .omitted, time: .shortened)
        }
        let count = sessions.count
        let what = count == 1 ? "1 work session" : "\(count) work sessions"
        let forWhat = deadline.map { " for \($0.title)" } ?? ""
        return "Booked \(what)\(forWhat): \(times.joined(separator: ", ")). Tap one to move it."
    }

    /// New deadlines' sessions in a capture, grouped by deadline (in the order they came).
    static func booked(in created: [Item]) -> [(deadline: Item?, sessions: [Item])] {
        var order: [String] = []
        var groups: [String: [Item]] = [:]
        for item in created {
            guard let id = item.sessionFor else { continue }
            if groups[id] == nil { order.append(id) }
            groups[id, default: []].append(item)
        }
        return order.map { id in (deadline: created.first(where: { $0.id == id }), sessions: groups[id] ?? []) }
    }

    /// How a deadline's sessions are going: 1 of 3 done.
    static func progress(of deadline: Item, among items: [Item]) -> (done: Int, total: Int) {
        let sessions = items.filter { $0.sessionFor == deadline.id && $0.deletedAt == nil && $0.status != .dropped }
        return (sessions.filter { $0.status == .done }.count, sessions.count)
    }
}

/// School & work tags, only for people who want them (Profile). Off by default: then no
/// chips, no tags and no area picker anywhere, and nothing about areas to think about.
/// Things are still tagged quietly, so turning it on later sorts what's already there.
enum Areas {
    static let enabledKey = "areasOn"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
}

/// "All · Personal · School · Work" on Home: one tap to see only school things, without
/// a separate mode. Personal is everything not tagged school or work.
enum AreaFilter {
    static let storageKey = "areaFilter"

    /// The Calendar's chips: Personal, plus only the areas I actually have, from my work
    /// and school schedules and (with areas on) things tagged school or work. Adding a work
    /// schedule never brings a School chip with it. Empty: no chips at all.
    static func calendarChips(schedules: [Schedule], items: [Item], areasOn: Bool) -> [Item.Area] {
        var have = Set(schedules.filter { $0.deletedAt == nil }.map(\.area))
        if areasOn {
            for item in items where item.deletedAt == nil && (item.status == .open || item.status == .waiting) {
                if let area = item.area { have.insert(area) }
            }
        }
        have.remove(.personal)
        guard !have.isEmpty else { return [] }
        return Item.Area.allCases.filter { $0 == .personal || have.contains($0) }
    }

    /// The chips only show up once something open is tagged school or work.
    static func offered(_ items: [Item]) -> Bool {
        items.contains { $0.deletedAt == nil && $0.area != nil && $0.area != .personal
            && ($0.status == .open || $0.status == .waiting) }
    }

    /// The chips: Personal, then School and Work only when they're on my plate.
    static func areas(for plate: Set<SetupAnswers.Plate>) -> [Item.Area] {
        Item.Area.allCases.filter { area in
            switch area {
            case .personal: true
            case .school: plate.contains(.school)
            case .work: plate.contains(.work)
            }
        }
    }

    /// "" (or anything unknown) = everything.
    static func apply(_ items: [Item], _ raw: String) -> [Item] {
        guard let area = Item.Area(rawValue: raw) else { return items }
        return items.filter { ($0.area ?? .personal) == area }
    }
}
