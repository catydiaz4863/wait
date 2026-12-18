import Foundation

/// "When can I do groceries?": the chat says what to look for, the phone finds the
/// times (around plans and work hours) and nothing is added until I tap one.
/// Pure, unit-tested.

/// What the backend asks the phone to look for.
struct FindTimeWire: Decodable, Equatable {
    var title: String
    var minutes: Int
    /// "2026-12-10"
    var from: String
    var to: String
    /// "", "morning", "afternoon", "evening", "night"
    var part: String
    /// Friends or a circle, as said ("Angel", "the crew"): worked out on the phone (40.5).
    var with: [String]? = nil
    /// "" a time together, "work" when they work, "free" when they're free.
    var look: String? = nil
}

/// Times to pick from, for one thing (or just "free").
struct FreeTimes: Equatable {
    /// "Groceries"; empty when I only asked when I'm free.
    var title: String
    var minutes: Int
    var options: [Date]
    /// With friends (40.5): names as said. Their times are found on the phone from what
    /// they share with me, and never go back to the AI.
    var with: [String] = []
    var look: String = ""
    var from: Date?
    var to: Date?
    var part: String = ""
}

extension CaptureMapper {
    static let freeTimeCount = 3

    /// The first free times between those days, one per day first. Nil when nothing was asked.
    static func freeTimes(
        _ wire: FindTimeWire?, among items: [Item], hours: Slotting.Window, now: Date, calendar: Calendar
    ) -> FreeTimes? {
        guard let wire, let from = day(wire.from, calendar: calendar), let to = day(wire.to, calendar: calendar) else {
            return nil
        }
        var days: [Date] = []
        var current = max(from, calendar.startOfDay(for: now))
        while current <= to, days.count < 14 {
            days.append(current)
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        let window = PartOfDay(rawValue: wire.part).map { Slotting.window(for: $0) } ?? hours
        let minutes = min(max(wire.minutes, 5), 480)
        let with = (wire.with ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !with.isEmpty {
            return FreeTimes(title: wire.title.trimmingCharacters(in: .whitespacesAndNewlines), minutes: minutes,
                             options: [], with: with, look: wire.look ?? "", from: days.first ?? from, to: to,
                             part: wire.part)
        }
        let options = Slotting.options(minutes: minutes, days: days, window: window, among: items,
                                       count: freeTimeCount, now: now, calendar: calendar)
        return FreeTimes(title: wire.title.trimmingCharacters(in: .whitespacesAndNewlines), minutes: minutes,
                         options: options)
    }

    /// The to-do a tapped time becomes.
    static func item(for free: FreeTimes, at start: Date) -> Item {
        var item = Item(title: free.title.isEmpty ? "Free time" : free.title)
        item.kind = .task
        item.timePrecision = .exact
        item.startAt = start
        item.endAt = start.addingTimeInterval(TimeInterval(free.minutes * 60))
        return item
    }

    /// "Sat 10:00 AM", "Today 6:30 PM", "Tomorrow 9:00 AM".
    static func optionLabel(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone))
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow \(time)"
        }
        let day = date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated))
        return "\(day) \(time)"
    }
}
