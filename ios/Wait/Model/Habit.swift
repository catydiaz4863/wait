import Foundation
import GRDB

/// Something I'm trying to make a routine: "Gym, 3 times a week", "Water the plants,
/// every day". Not an item: it never goes overdue. It can have a usual time ("Mon,
/// Wed, Fri 6–7 PM"), which is remembered, not booked: it only shows on the calendar
/// (and counts as busy) if I turn that on. Progress is counted by the week, so any days work and a
/// missed day never breaks anything. See Logic/Habits.swift and docs/PRD.md.
struct Habit: Identifiable, Equatable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var emoji: String = "✨"
    /// Times a week I'm going for, 1–7 (7 = every day).
    var perWeek: Int = 3
    /// Where I do it (the gym), picked from search. Later wait. can notice I'm there.
    var place: Place?
    // Optional details (all optional so habits from older apps still decode):
    /// Minutes from midnight, "usually 6–7 PM".
    var usualStart: Int?
    var usualEnd: Int?
    /// Usual weekdays, 1 = Sunday … 7 = Saturday. Nil or empty: any day.
    var usualDays: [Int]?
    /// Show the usual time on my calendar. Off unless I ask.
    var onCalendar: Bool?
    /// Where I usually do it, as typed or said ("Planet Fitness"), when it isn't a picked place.
    var usualPlace: String?
    /// My own words about it: the steps of "Morning routine", what I do at the gym.
    var notes: String?
    /// Where it sits in my habits (I drag to reorder). Nil: after the ordered ones, oldest first.
    var position: Double?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    static let perWeekRange = 1...7

    /// "3× a week", "Every day".
    var rhythm: String {
        perWeek >= 7 ? "Every day" : perWeek == 1 ? "Once a week" : "\(perWeek)× a week"
    }

    /// Has a usual time I can see.
    var hasUsualTime: Bool { usualStart != nil && usualEnd != nil && usualStart != usualEnd }

    /// The notes, if there's anything in them.
    var noteText: String? {
        let text = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// My order: ones I placed first by position, then the rest oldest first.
    static func inOrder(_ a: Habit, _ b: Habit) -> Bool {
        switch (a.position, b.position) {
        case let (x?, y?) where x != y: return x < y
        case (.some, nil): return true
        case (nil, .some): return false
        default: return a.createdAt < b.createdAt
        }
    }

    /// Where I usually do it: a picked place's name, else what I typed.
    var whereName: String? {
        if let place { return place.name }
        let typed = usualPlace?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return typed.isEmpty ? nil : typed
    }
}

/// "I did it" for one habit on one day. One per habit and day: the id is built from
/// both, so two phones logging the same day make the same record. Undoing a check
/// soft-deletes it, so the undo syncs too.
struct HabitCheck: Identifiable, Equatable, Codable {
    var id: String
    var habitId: String
    /// The local day, "2026-12-09".
    var day: String
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    init(habitId: String, day: String, now: Date = Date()) {
        self.id = Self.id(habitId: habitId, day: day)
        self.habitId = habitId
        self.day = day
        self.createdAt = now
        self.updatedAt = now
    }

    static func id(habitId: String, day: String) -> String { "\(habitId)_\(day)" }
}

// Like items, the sync flag lives in a `needsSync` column only.
extension Habit: FetchableRecord, PersistableRecord {
    static let databaseTableName = "habit"
}

extension HabitCheck: FetchableRecord, PersistableRecord {
    static let databaseTableName = "habitCheck"
}
