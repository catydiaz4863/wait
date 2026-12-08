import Foundation

/// The evening "tell me about your day": when wait. offers it, and remembering that I
/// already did it (or waved it off) today. The talk itself is never kept: the
/// recording is deleted once it's written down, and the words are only sent to wait.
/// to pull out what changed (see DebriefView).
enum Debrief {
    /// From 6 PM (5 for early birds, 8 for night owls) until 3 AM counts as "tonight".
    static var startHour: Int { SetupAnswers.current().day.debriefHour }
    static let endHour = 3

    static let storageKey = "debriefDay"

    /// The day this evening belongs to (just after midnight is still last night).
    static func evening(of now: Date, calendar: Calendar = .current) -> Date? {
        let hour = calendar.component(.hour, from: now)
        if hour >= startHour { return calendar.startOfDay(for: now) }
        if hour < endHour { return calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) }
        return nil
    }

    /// "2026-12-07" for tonight, nil during the day.
    static func eveningKey(_ now: Date, calendar: Calendar = .current) -> String? {
        evening(of: now, calendar: calendar).map { Habits.dayKey($0, calendar: calendar) }
    }

    /// Show the Home card: it's evening and I haven't talked (or said "not tonight") yet.
    static func offers(now: Date, handled: String?, calendar: Calendar = .current) -> Bool {
        guard let key = eveningKey(now, calendar: calendar) else { return false }
        return handled != key
    }

    /// Done or waved off for tonight; the card stays away until tomorrow evening.
    static func markHandled(now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        guard let key = eveningKey(now, calendar: calendar) else { return }
        defaults.set(key, forKey: storageKey)
    }
}
