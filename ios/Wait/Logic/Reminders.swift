import Foundation

/// Which reminders a thing gets, and "keep reminding me". Pure logic, unit-tested.
///
/// By default it follows how I plan (SetupAnswers.Planning):
/// - By the hour: plans the night before, 1 hour and 10 min before, "Did it happen?" after.
/// - In between: early, can't-miss or must-do plans the night before; 30 min before.
/// - Messy (loose): only can't-miss plans the night before; 30 min before must-dos and
///   can't-miss plans; no "Did it happen?" (the evening check-in covers it).
/// A to-do with a time always pings at its time; important ones get a heads-up too.
/// Any one thing can have its own (Item.reminders), whatever the style.
enum Reminders {
    /// The heads-ups the editor offers, in minutes before (0 = at the time).
    static let options = [60, 30, 10, 0]
    /// "Keep reminding me" every…
    static let keepOptions = [15, 30, 60]
    /// At most this many "keep reminding me" pings for one thing, so one doesn't crowd
    /// out the rest (iOS keeps 64 pending notifications per app).
    static let keepLimit = 12

    /// Before this hour counts as an early start ("Dentist 8:30 AM · early start").
    static let earlyHour = 10

    /// What this thing gets: mine if I picked, else my style's.
    static func choice(for item: Item, planning: SetupAnswers.Planning, calendar: Calendar = .current) -> ReminderChoice {
        item.reminders ?? defaults(for: item, planning: planning, calendar: calendar)
    }

    static func defaults(for item: Item, planning: SetupAnswers.Planning, calendar: Calendar = .current) -> ReminderChoice {
        let important = item.importance == .must || item.firmness == .locked
        let timed = item.timePrecision == .exact && item.startAt != nil
        let early = item.startAt.map { isEarly($0, item: item, calendar: calendar) } ?? false

        guard item.kind == .plan else {
            // To-dos: at their time; important ones get a heads-up first.
            guard timed else { return ReminderChoice(nightBefore: false, minutesBefore: []) }
            switch planning {
            case .byTheHour: return ReminderChoice(nightBefore: false, minutesBefore: important ? [60, 0] : [10, 0])
            case .inBetween: return ReminderChoice(nightBefore: false, minutesBefore: important ? [30, 0] : [0])
            case .messy: return ReminderChoice(nightBefore: false, minutesBefore: important ? [30, 0] : [0])
            }
        }
        switch planning {
        case .byTheHour:
            return ReminderChoice(nightBefore: true, minutesBefore: timed ? [60, 10] : [])
        case .inBetween:
            return ReminderChoice(nightBefore: early || important, minutesBefore: timed ? [30] : [])
        case .messy:
            return ReminderChoice(nightBefore: item.firmness == .locked, minutesBefore: timed && important ? [30] : [])
        }
    }

    /// "Did it happen?" after a plan: not for loose planners.
    static func asksAfter(planning: SetupAnswers.Planning) -> Bool { planning != .messy }

    static func isEarly(_ start: Date, item: Item, calendar: Calendar) -> Bool {
        if item.timePrecision == .exact { return calendar.component(.hour, from: start) < earlyHour }
        return item.timePrecision == .partOfDay && item.partOfDay == .morning
    }

    /// "Keep reminding me" times. A plan: from its first heads-up until it starts. A
    /// to-do: from its time until quiet hours that day. Never before `now`, never in
    /// quiet hours, at most `keepLimit`. The first one is the normal reminder, so it's
    /// left out here.
    static func keepTimes(
        for item: Item, every minutes: Int, choice: ReminderChoice, now: Date,
        rules: NotificationRules, calendar: Calendar
    ) -> [Date] {
        guard minutes > 0, item.timePrecision == .exact, let start = item.startAt else { return [] }
        let step = TimeInterval(minutes * 60)
        let first: Date
        let last: Date
        if item.kind == .plan {
            first = start.addingTimeInterval(-TimeInterval((choice.minutesBefore.max() ?? 0) * 60))
            last = start
        } else {
            first = start
            let quiet = calendar.date(
                bySettingHour: rules.quietStartHour, minute: rules.quietStartMinute, second: 0, of: start)
            last = quiet.map { $0 > start ? $0 : calendar.date(byAdding: .day, value: 1, to: $0) ?? $0 }
                ?? start.addingTimeInterval(12 * 3600)
        }
        var times: [Date] = []
        var next = first.addingTimeInterval(step)
        while next <= last, times.count < keepLimit {
            if next > now, !rules.isQuiet(next, calendar: calendar) { times.append(next) }
            next = next.addingTimeInterval(step)
        }
        return times
    }

    /// "From 1:30 PM until you answer, every 30 min. Stops at 2:00 when it starts."
    static func keepSummary(for item: Item, every minutes: Int, choice: ReminderChoice) -> String {
        let every = minutes == 60 ? "every hour" : "every \(minutes) min"
        guard item.timePrecision == .exact, let start = item.startAt else {
            return "Give it a time first: it starts then."
        }
        let clock = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        if item.kind == .plan {
            let from = start.addingTimeInterval(-TimeInterval((choice.minutesBefore.max() ?? 0) * 60))
            return "From \(clock(from)) until you answer, \(every). Stops at \(clock(start)) when it starts."
        }
        return "From \(clock(start)) until you tap Done, \(every). Quiet overnight."
    }

    /// "30 min before · the night before", for the item's details.
    static func summary(_ choice: ReminderChoice, keep: Int?) -> String {
        var parts = choice.minutesBefore.sorted(by: >).map(label)
        if choice.nightBefore { parts.append("the night before") }
        if let keep { parts.append(keep == 60 ? "keeps reminding every hour" : "keeps reminding every \(keep) min") }
        return parts.isEmpty ? "No reminders" : parts.joined(separator: " · ")
    }

    /// "1 hour before", "30 min before", "At the time".
    static func label(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "At the time"
        case 60: return "1 hour before"
        default: return minutes % 60 == 0 ? "\(minutes / 60) hours before" : "\(minutes) min before"
        }
    }
}

/// "On my way": this one's answered, so "keep reminding me" stops. Kept on this phone,
/// keyed by item and start time, so moving it starts fresh.
enum KeepRemindingAnswers {
    private static let key = "keepRemindingAnswered"

    static func answered(_ defaults: UserDefaults = .standard) -> [String: Date] {
        (defaults.dictionary(forKey: key) as? [String: Double] ?? [:]).mapValues { Date(timeIntervalSince1970: $0) }
    }

    static func isAnswered(_ item: Item, in answered: [String: Date]) -> Bool {
        guard let start = item.startAt, let at = answered[item.id] else { return false }
        return abs(at.timeIntervalSince(start)) < 1
    }

    static func answer(_ item: Item, _ defaults: UserDefaults = .standard) {
        guard let start = item.startAt else { return }
        var all = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        // Old answers for things long past go away.
        let cutoff = Date().addingTimeInterval(-2 * 86400).timeIntervalSince1970
        all = all.filter { $0.value > cutoff }
        all[item.id] = start.timeIntervalSince1970
        defaults.set(all, forKey: key)
    }
}
