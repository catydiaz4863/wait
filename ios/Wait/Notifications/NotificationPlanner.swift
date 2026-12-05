import Foundation

/// When notifications may fire. Fixed for now; editable in settings later (PRD §5.2).
struct NotificationRules {
    var briefHour = 8
    var briefMinute = 0
    var sweepHour = 20
    var sweepMinute = 0
    /// Nothing fires from quietStart until quietEnd (overnight).
    var quietStartHour = 22
    var quietStartMinute = 0
    var quietEndHour = 7
    var quietEndMinute = 30
    /// Heads-up before something with an exact time.
    var reminderLead: TimeInterval = 60 * 60
    /// "Did it happen?" this long after an exact start (when there's no end time).
    var checkInAfterStart: TimeInterval = 60 * 60
    /// …or this long after the end time, if there is one.
    var checkInAfterEnd: TimeInterval = 15 * 60
    var daysAhead = 7
    /// iOS keeps at most 64 pending notifications per app; leave room for the lab.
    var maxPending = 60

    static let standard = NotificationRules()

    func isQuiet(_ date: Date, calendar: Calendar) -> Bool {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        let start = quietStartHour * 60 + quietStartMinute
        let end = quietEndHour * 60 + quietEndMinute
        if start > end {
            return minutes >= start || minutes < end
        }
        return minutes >= start && minutes < end
    }
}

struct PlannedNotification: Equatable {
    enum Kind: String {
        case brief, sweep, reminder, checkIn
    }

    /// Deterministic, so re-planning replaces instead of duplicating.
    let id: String
    let kind: Kind
    let fireDate: Date
    let title: String
    let body: String
    let itemID: String?
}

/// Decides every notification for the coming days from the current items.
/// Pure logic: no iOS APIs, fully unit-tested. Re-run after every change.
enum NotificationPlanner {
    static let idPrefix = "wait."

    static func plan(
        items: [Item],
        now: Date,
        rules: NotificationRules = .standard,
        calendar: Calendar = .current
    ) -> [PlannedNotification] {
        let today = calendar.startOfDay(for: now)
        guard let horizon = calendar.date(byAdding: .day, value: rules.daysAhead, to: today) else { return [] }
        var planned: [PlannedNotification] = []

        // Morning brief and evening sweep for each day.
        for offset in 0..<rules.daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            if let briefAt = calendar.date(bySettingHour: rules.briefHour, minute: rules.briefMinute, second: 0, of: day),
               let brief = brief(items: items, at: briefAt, calendar: calendar) {
                planned.append(brief)
            }
            if let sweepAt = calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: day),
               let sweep = sweep(items: items, at: sweepAt, calendar: calendar) {
                planned.append(sweep)
            }
        }

        // Heads-up and "did it happen?" for anything with an exact time.
        for item in items where item.status == .open || item.status == .waiting {
            guard item.timePrecision == .exact, let start = item.startAt else { continue }
            let time = start.formatted(date: .omitted, time: .shortened)

            planned.append(PlannedNotification(
                id: "\(idPrefix)remind.\(item.id)",
                kind: .reminder,
                fireDate: start.addingTimeInterval(-rules.reminderLead),
                title: item.title,
                body: "In 1 hour · \(time)" + (item.firmness == .locked ? " · 🔒 can't miss" : ""),
                itemID: item.id))

            let checkInAt = item.endAt.map { $0.addingTimeInterval(rules.checkInAfterEnd) }
                ?? start.addingTimeInterval(rules.checkInAfterStart)
            planned.append(PlannedNotification(
                id: "\(idPrefix)checkin.\(item.id)",
                kind: .checkIn,
                fireDate: checkInAt,
                title: item.title,
                body: "Did it happen?",
                itemID: item.id))
        }

        return Array(
            planned
                .filter { $0.fireDate > now && $0.fireDate < horizon && !rules.isQuiet($0.fireDate, calendar: calendar) }
                .sorted { $0.fireDate < $1.fireDate }
                .prefix(rules.maxPending))
    }

    // MARK: - Brief & sweep

    /// "Today · 3 things" with the first few lines. Nil when the day is empty:
    /// no notification is better than a useless one.
    static func brief(items: [Item], at date: Date, calendar: Calendar = .current) -> PlannedNotification? {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        guard !agenda.today.isEmpty else { return nil }

        let count = agenda.today.count
        var lines = agenda.today.prefix(4).map { line(for: $0, at: date, calendar: calendar) }
        if count > 4 { lines.append("+\(count - 4) more") }

        return PlannedNotification(
            id: "\(idPrefix)brief.\(dayKey(date, calendar: calendar))",
            kind: .brief,
            fireDate: date,
            title: count == 1 ? "Today · 1 thing" : "Today · \(count) things",
            body: lines.joined(separator: "\n"),
            itemID: nil)
    }

    /// What got done, what's left, and any can't-miss plans tomorrow.
    static func sweep(items: [Item], at date: Date, calendar: Calendar = .current) -> PlannedNotification? {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        let done = agenda.doneToday.count
        let left = agenda.today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        let tomorrowLocked = agenda.upcoming
            .first { group in tomorrow.map { calendar.isDate(group.day, inSameDayAs: $0) } ?? false }?
            .items.filter { $0.firmness == .locked } ?? []

        guard done > 0 || !left.isEmpty || !tomorrowLocked.isEmpty else { return nil }

        var lines: [String] = []
        if left.isEmpty {
            if done > 0 { lines.append("All clear. Nice.") }
        } else {
            let names = left.prefix(3).map(\.title).joined(separator: ", ")
            let more = left.count > 3 ? " +\(left.count - 3) more" : ""
            lines.append("Still open: \(names)\(more)")
        }
        if !tomorrowLocked.isEmpty {
            let plans = tomorrowLocked.map { line(for: $0, at: date, calendar: calendar) }.joined(separator: ", ")
            lines.append("Tomorrow: \(plans)")
        }

        return PlannedNotification(
            id: "\(idPrefix)sweep.\(dayKey(date, calendar: calendar))",
            kind: .sweep,
            fireDate: date,
            title: done == 0 ? "How'd today go?" : (done == 1 ? "1 thing done today ✨" : "\(done) things done today ✨"),
            body: lines.joined(separator: "\n"),
            itemID: nil)
    }

    /// One line per item: "11:00 AM · Brunch with Ana", "🔒 Concert", "Pay rent · since Tue".
    static func line(for item: Item, at date: Date, calendar: Calendar) -> String {
        let lock = item.firmness == .locked ? "🔒 " : ""
        if item.isOverdue(now: date, calendar: calendar), let start = item.startAt {
            return "\(lock)\(item.title) · since \(ItemFormat.shortDay(start, now: date, calendar: calendar))"
        }
        if let time = ItemFormat.timeLabel(for: item, now: date, showsDay: false, calendar: calendar), !time.isEmpty {
            return "\(time) · \(lock)\(item.title)"
        }
        return "\(lock)\(item.title)"
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
