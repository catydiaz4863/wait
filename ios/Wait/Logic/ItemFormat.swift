import Foundation

/// Human-readable labels for items: content first, short enough for one line.
enum ItemFormat {
    /// A plan's level, in the words the app uses everywhere: Locked, Flexible, Maybe.
    static func levelLabel(_ firmness: Item.Firmness) -> String {
        switch firmness {
        case .locked: return "Locked"
        case .flexible: return "Flexible"
        case .tentative: return "Maybe"
        }
    }

    /// One line on what the level means and does.
    static func levelDetail(_ firmness: Item.Firmness) -> String {
        switch firmness {
        case .locked: return "Booked. The time never moves, and you're reminded the night before."
        case .flexible: return "Happening, but the time can move."
        case .tentative: return "Might not happen. No reminders, just one \u{201C}Still going?\u{201D} a couple of days before."
        }
    }

    /// e.g. "Since Tue · Must", "11:00 AM · Maybe", "Sat – Sun", "Waiting on Priya".
    static func meta(for item: Item, now: Date, showsDay: Bool, calendar: Calendar = .current) -> String? {
        var parts: [String] = []

        if item.isOverdue(now: now, calendar: calendar), let start = item.startAt {
            parts.append("Since \(shortDay(start, now: now, calendar: calendar))")
        } else if let time = timeLabel(for: item, now: now, showsDay: showsDay, calendar: calendar) {
            parts.append(time)
        }
        if item.importance == .must && item.status != .done { parts.append("Must") }
        if item.firmness == .tentative { parts.append("Maybe") }
        if let waitingOn = item.waitingOn, !waitingOn.isEmpty { parts.append("Waiting on \(waitingOn)") }
        if item.timePrecision == .none, item.status != .done, let next = item.nextCheckAt {
            parts.append("Back \(shortDay(next, now: now, calendar: calendar))")
        }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func timeLabel(for item: Item, now: Date, showsDay: Bool, calendar: Calendar = .current) -> String? {
        guard let start = item.startAt else { return nil }
        let day = showsDay ? shortDay(start, now: now, calendar: calendar) : nil

        switch item.timePrecision {
        case .none:
            return nil
        case .day:
            return day
        case .partOfDay:
            let part = item.partOfDay?.label ?? ""
            return [day, part].compactMap { $0 }.joined(separator: " ")
        case .exact:
            let time = start.formatted(date: .omitted, time: .shortened)
            return [day, time].compactMap { $0 }.joined(separator: " ")
        case .range:
            guard let end = item.endAt else { return day }
            let format = Date.FormatStyle().weekday(.abbreviated)
            if showsDay {
                let long = Date.FormatStyle().month(.abbreviated).day()
                return "\(start.formatted(long)) – \(end.formatted(long))"
            }
            return "\(start.formatted(format)) – \(end.formatted(format))"
        }
    }

    /// The left-hand column of today's schedule: "11:00 AM", "Evening", "All day".
    static func scheduleLabel(for item: Item) -> String {
        switch item.timePrecision {
        case .exact:
            return item.startAt?.formatted(date: .omitted, time: .shortened) ?? ""
        case .partOfDay:
            return item.partOfDay?.label ?? "Today"
        case .range:
            return "All day"
        case .day, .none:
            return "Any time"
        }
    }

    /// "7:00 – 8:30 PM", "Evening", "Dec 20 – Dec 27", or nil for a plain day.
    static func timeOfDay(for item: Item) -> String? {
        guard let start = item.startAt else { return nil }
        switch item.timePrecision {
        case .exact:
            let from = start.formatted(date: .omitted, time: .shortened)
            guard let end = item.endAt else { return from }
            return "\(from) – \(end.formatted(date: .omitted, time: .shortened))"
        case .partOfDay:
            return item.partOfDay?.label
        case .range:
            guard let end = item.endAt else { return nil }
            let style = Date.FormatStyle().month(.abbreviated).day()
            return "\(start.formatted(style)) – \(end.formatted(style))"
        case .day, .none:
            return nil
        }
    }

    /// "Today", "Tomorrow", "In 8 days".
    static func relativeDay(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<0: return days == -1 ? "Yesterday" : "\(-days) days ago"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "In \(days) days"
        }
    }

    /// Section header for a day in the next 7 days.
    static func dayHeader(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        if let tomorrow, calendar.isDate(day, inSameDayAs: tomorrow) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// "Tue" within the coming week, "Jan 12" otherwise.
    static func shortDay(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        if day == today { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), day == tomorrow { return "Tomorrow" }
        let distance = abs(calendar.dateComponents([.day], from: today, to: day).day ?? 99)
        if distance < 7 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
