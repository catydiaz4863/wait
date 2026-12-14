import Foundation

/// The "When" choice in the editor, and how it maps onto an Item's fuzzy time.
struct WhenSelection: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case none, today, tonight, tomorrow, weekend, custom

        var id: String { rawValue }

        var label: String {
            switch self {
            case .none: return "No date"
            case .today: return "Today"
            case .tonight: return "Tonight"
            case .tomorrow: return "Tomorrow"
            case .weekend: return "This weekend"
            case .custom: return "Pick a day…"
            }
        }
    }

    /// For a picked day: how precise the time is.
    enum Mode: Hashable {
        case allDay
        case part(PartOfDay)
        case exact

        static let all: [Mode] = [Mode.allDay] + PartOfDay.allCases.map { Mode.part($0) } + [Mode.exact]

        var label: String {
            switch self {
            case .allDay: return "Any time"
            case .part(let part): return part.label
            case .exact: return "Set a time…"
            }
        }
    }

    var kind: Kind = .none
    /// The picked day (and time, for `.exact`). Used when `kind == .custom`.
    var date: Date = Date()
    var mode: Mode = .allDay
    /// Kept when editing an existing multi-day item that isn't "this weekend".
    var rangeEnd: Date?
    /// How long it lasts, in minutes, for a set time. Nil: no end time.
    var duration: Int?

    /// The quick lengths offered under a set time.
    static let quickLengths = [30, 60, 120, 180]

    /// "30 min", "1 hr", "1 hr 30 min", "2 hrs".
    static func lengthLabel(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        let hourText = hours == 1 ? "1 hr" : "\(hours) hrs"
        return rest == 0 ? hourText : "\(hourText) \(rest) min"
    }

    /// The quick picks, before anything is set.
    static let quickPicks: [Kind] = [.today, .tonight, .tomorrow, .weekend, .custom]

    /// How precise the time is, whichever quick pick made it ("Tonight" is evening).
    var shownMode: Mode {
        switch kind {
        case .custom: return rangeEnd == nil ? mode : .allDay
        case .tonight: return .part(.evening)
        case .none, .today, .tomorrow, .weekend: return .allDay
        }
    }

    /// The same choice as a picked day, so its day and time can be changed on their own.
    /// ("This weekend" stays as it is: it's two days.)
    func pinned(now: Date, calendar: Calendar) -> WhenSelection {
        guard kind != .custom, kind != .weekend, kind != .none else { return self }
        var item = Item(title: "")
        apply(to: &item, now: now, calendar: calendar)
        var pinned = WhenSelection(kind: .custom, date: item.startAt ?? calendar.startOfDay(for: now), mode: shownMode)
        pinned.duration = duration
        return pinned
    }

    /// A first time for a day that had none: the next hour today, else 9 AM.
    static func firstTime(on day: Date, now: Date, calendar: Calendar) -> Date {
        if calendar.isDate(day, inSameDayAs: now) {
            let next = min(calendar.component(.hour, from: now) + 1, 23)
            return calendar.date(bySettingHour: next, minute: 0, second: 0, of: day) ?? day
        }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    /// Writes this choice into an item's time fields.
    func apply(to item: inout Item, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        item.endAt = nil
        item.partOfDay = nil

        switch kind {
        case .none:
            item.timePrecision = .none
            item.startAt = nil
        case .today:
            item.timePrecision = .day
            item.startAt = today
        case .tonight:
            item.timePrecision = .partOfDay
            item.startAt = today
            item.partOfDay = .evening
        case .tomorrow:
            item.timePrecision = .day
            item.startAt = calendar.date(byAdding: .day, value: 1, to: today)
        case .weekend:
            let (saturday, sunday) = Self.weekend(from: now, calendar: calendar)
            item.timePrecision = saturday == sunday ? .day : .range
            item.startAt = saturday
            item.endAt = saturday == sunday ? nil : sunday
        case .custom:
            let day = calendar.startOfDay(for: date)
            if let rangeEnd, calendar.startOfDay(for: rangeEnd) > day {
                item.timePrecision = .range
                item.startAt = day
                item.endAt = calendar.startOfDay(for: rangeEnd)
                return
            }
            switch mode {
            case .allDay:
                item.timePrecision = .day
                item.startAt = day
            case .part(let part):
                item.timePrecision = .partOfDay
                item.startAt = day
                item.partOfDay = part
            case .exact:
                item.timePrecision = .exact
                item.startAt = date
                if let duration, duration > 0 {
                    item.endAt = date.addingTimeInterval(TimeInterval(duration * 60))
                }
            }
        }
    }

    /// Reads an existing item back into an editor selection.
    static func from(_ item: Item) -> WhenSelection {
        guard item.timePrecision != .none, let start = item.startAt else { return WhenSelection() }
        var selection = WhenSelection(kind: .custom, date: start)
        switch item.timePrecision {
        case .none, .day:
            selection.mode = .allDay
        case .partOfDay:
            selection.mode = item.partOfDay.map { .part($0) } ?? .allDay
        case .exact:
            selection.mode = .exact
            if let end = item.endAt, end > start {
                selection.duration = Int((end.timeIntervalSince(start) / 60).rounded())
            }
        case .range:
            selection.mode = .allDay
            selection.rangeEnd = item.endAt
        }
        return selection
    }

    /// The coming Saturday–Sunday. On a Saturday that's today–tomorrow;
    /// on a Sunday it's just today.
    static func weekend(from now: Date, calendar: Calendar) -> (Date, Date) {
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)  // 1 = Sunday, 7 = Saturday
        if weekday == 1 { return (today, today) }
        let daysToSaturday = 7 - weekday
        let saturday = calendar.date(byAdding: .day, value: daysToSaturday, to: today) ?? today
        let sunday = calendar.date(byAdding: .day, value: 1, to: saturday) ?? saturday
        return (saturday, sunday)
    }
}
