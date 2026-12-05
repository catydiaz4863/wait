import Foundation

/// The hours my day really runs, so wait. picks times I'd actually use.
/// I can set them in Settings; otherwise they're learned from when I finish things;
/// with too little history, the standard 9 AM - 9:30 PM. Pure logic, unit-tested.
enum Rhythm {
    enum Source: Equatable {
        /// I set them in Settings.
        case mine
        /// Learned from when I finished things.
        case learned(count: Int)
        /// Not enough history yet.
        case standard
    }

    static let minimumHistory = 10
    static let lookBack: TimeInterval = 45 * 24 * 60 * 60

    // Settings (UserDefaults), minutes after midnight.
    private static let setKey = "dayHoursSet"
    private static let startKey = "dayStart"
    private static let endKey = "dayEnd"

    static func savedHours(_ defaults: UserDefaults = .standard) -> Slotting.Window? {
        guard defaults.bool(forKey: setKey) else { return nil }
        let start = defaults.integer(forKey: startKey), end = defaults.integer(forKey: endKey)
        return end > start ? Slotting.Window(start: start, end: end) : nil
    }

    static func save(_ hours: Slotting.Window?, _ defaults: UserDefaults = .standard) {
        defaults.set(hours != nil, forKey: setKey)
        if let hours {
            defaults.set(hours.start, forKey: startKey)
            defaults.set(hours.end, forKey: endKey)
        }
    }

    /// The hours to use now, and where they came from.
    static func hours(
        items: [Item], now: Date, calendar: Calendar, defaults: UserDefaults = .standard
    ) -> (window: Slotting.Window, source: Source) {
        if let mine = savedHours(defaults) { return (mine, .mine) }
        if let learned = learned(from: items, now: now, calendar: calendar) {
            return (learned.window, .learned(count: learned.count))
        }
        return (Slotting.day, .standard)
    }

    /// From when I checked things off in the last 45 days: from a bit before my usual
    /// earliest to a bit after my usual latest (ignoring the odd early or late one).
    static func learned(from items: [Item], now: Date, calendar: Calendar) -> (window: Slotting.Window, count: Int)? {
        let since = now.addingTimeInterval(-lookBack)
        let minutes: [Int] = items.compactMap { item in
            guard item.status == .done, let done = item.completedAt, done > since, done <= now else { return nil }
            let parts = calendar.dateComponents([.hour, .minute], from: done)
            let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            return minute < 4 * 60 ? minute + 24 * 60 : minute  // 1 AM counts as a late night
        }.sorted()
        guard minutes.count >= minimumHistory else { return nil }

        let early = minutes[minutes.count / 10]
        let late = minutes[(minutes.count * 9) / 10]
        var start = (early / 30) * 30 - 30
        var end = ((late + 29) / 30) * 30 + 30
        start = min(max(start, 6 * 60), 12 * 60)
        end = min(max(end, 17 * 60), 23 * 60 + 30)
        if end - start < 8 * 60 { end = min(start + 8 * 60, 23 * 60 + 30) }
        return (Slotting.Window(start: start, end: end), minutes.count)
    }

    /// "9 AM – 9:30 PM"
    static func label(_ window: Slotting.Window) -> String {
        "\(clock(window.start)) – \(clock(window.end))"
    }

    static func clock(_ minutes: Int) -> String {
        let hour = (minutes / 60) % 24, minute = minutes % 60
        let suffix = hour < 12 ? "AM" : "PM"
        let shown = hour % 12 == 0 ? 12 : hour % 12
        return minute == 0 ? "\(shown) \(suffix)" : String(format: "%d:%02d %@", shown, minute, suffix)
    }
}
