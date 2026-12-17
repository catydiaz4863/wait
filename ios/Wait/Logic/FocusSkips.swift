import Foundation

/// "Later" on Do this now: skip it for the rest of today and show the next one. It comes
/// back tomorrow. Only on this phone, and never in the inbox (that's for friends).
enum FocusSkips {
    static let idsKey = "focusSkipped"
    static let dayKey = "focusSkippedDay"

    static func ids(now: Date, calendar: Calendar = .current, _ defaults: UserDefaults = .standard) -> Set<String> {
        guard defaults.string(forKey: dayKey) == day(now, calendar) else { return [] }
        return Set(defaults.stringArray(forKey: idsKey) ?? [])
    }

    static func skip(_ itemId: String, now: Date, calendar: Calendar = .current, _ defaults: UserDefaults = .standard) {
        var ids = ids(now: now, calendar: calendar, defaults)
        ids.insert(itemId)
        defaults.set(day(now, calendar), forKey: dayKey)
        defaults.set(ids.sorted(), forKey: idsKey)
    }

    static func reset(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: idsKey)
        defaults.removeObject(forKey: dayKey)
    }

    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
