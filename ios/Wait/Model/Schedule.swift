import Foundation
import GRDB

/// When I'm at work or school, optional, as many as I need ("Hospital", "Classes",
/// "Café"). wait. uses it to understand "after school", to pick times around it, and
/// to give a heads-up when a plan lands on it. Never a blocker. Three kinds:
/// - same every week: Mon–Fri 9–5, or different hours per day
/// - changes week to week: dated shifts, added in the editor or by telling the chat
/// - rotation: on for a while, off for a while (4 days on / 3 off, 3 months on / 3 off)
/// Dated shifts and days off adjust any kind. See Logic/Schedules.swift.
struct Schedule: Identifiable, Equatable, Codable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case weekly, changing, rotation
        var id: String { rawValue }

        var label: String {
            switch self {
            case .weekly: "Same every week"
            case .changing: "Changes week to week"
            case .rotation: "Rotation"
            }
        }
    }

    /// One weekday's hours. Minutes after midnight; an end before the start runs past
    /// midnight (a 7 PM – 7 AM night shift).
    struct DayHours: Codable, Equatable, Hashable {
        /// 1 = Sunday … 7 = Saturday (like Calendar).
        var weekday: Int
        var start: Int
        var end: Int
    }

    /// Hours on one date: a shift for a changing schedule, or a change to the usual.
    struct Shift: Codable, Equatable, Hashable, Identifiable {
        /// "2026-12-10"
        var day: String
        var start: Int
        var end: Int
        var id: String { "\(day) \(start)" }
    }

    struct Rotation: Codable, Equatable {
        enum Unit: String, Codable, CaseIterable, Identifiable {
            case days, weeks, months
            var id: String { rawValue }
        }
        var on: Int = 4
        var off: Int = 3
        var unit: Unit = .days
        /// The first "on" day of a cycle, "2026-12-01".
        var startDay: String
        var start: Int = 7 * 60
        var end: Int = 19 * 60
    }

    var id: String = UUID().uuidString
    var name: String
    /// Work or school (never personal).
    var area: Item.Area = .work
    var kind: Kind = .weekly
    var week: [DayHours] = []
    var rotation: Rotation?
    /// Dated hours: all of a changing schedule, or one-off changes to the others.
    var shifts: [Shift] = []
    /// Days off from the usual ("2026-12-24").
    var offDays: [String] = []
    /// How it looks on my calendar (38.8): one of ScheduleLook's raw values. Nil = the
    /// default (work Bold, school Soft, a second job Strong).
    var color: String?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
    /// Removed after it had already been used ("2026-12-29"): the hours before this day
    /// stay on the calendar for looking back, and nothing from this day on (W4).
    var endedOn: String?

    /// Still mine: not deleted and not ended. Only these count for anything ahead.
    var isCurrent: Bool { deletedAt == nil && endedOn == nil }
}

// Like items, the sync flag lives in a `needsSync` column only.
extension Schedule: FetchableRecord, PersistableRecord {
    static let databaseTableName = "schedule"
}
