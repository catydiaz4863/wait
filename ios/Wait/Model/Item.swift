import Foundation
import GRDB

/// Everything in wait. is an Item: plans, to-dos, open loops, money, recurring things.
/// See docs/PRD.md §4.
struct Item: Identifiable, Equatable, Codable {
    enum Kind: String, Codable, CaseIterable {
        case task, plan, loop, money, recurring
    }

    /// `must` carries forward and escalates; `nice` resurfaces rarely, then expires.
    enum Importance: String, Codable, CaseIterable {
        case must, nice
    }

    /// For plans: how fixed it is. `locked` = booked (never moved), `tentative` = Maybe.
    enum Firmness: String, Codable, CaseIterable {
        case tentative, flexible, locked
    }

    enum Status: String, Codable {
        case open, waiting, done, dropped
    }

    /// What part of life it belongs to. Personal unless I say it's for school or work,
    /// so those can be shown on their own (Home's filter) without a separate mode.
    enum Area: String, Codable, CaseIterable, Identifiable {
        case personal, school, work
        var id: String { rawValue }
        var title: String {
            switch self {
            case .personal: return "Personal"
            case .school: return "School"
            case .work: return "Work"
            }
        }
        var symbol: String {
            switch self {
            case .personal: return "person"
            case .school: return "graduationcap"
            case .work: return "briefcase"
            }
        }
    }

    var id: String = UUID().uuidString
    var title: String
    var kind: Kind = .task
    var importance: Importance = .nice
    var firmness: Firmness = .flexible
    var status: Status = .open

    // Fuzzy time (PRD §4.2), stored flat so the database can query it.
    var timePrecision: TimePrecision = .none
    /// Start of the day for day / part-of-day / range; the exact moment for `.exact`.
    var startAt: Date?
    /// Last day of a `.range`, or the end time of an `.exact` plan (optional).
    var endAt: Date?
    var partOfDay: PartOfDay?

    var waitingOn: String?
    /// Where it happens: "Casa Mono, 52 Irving Pl". Tapping it opens Maps.
    var location: String?
    /// The real place behind `location`, when I picked it from search.
    var place: Place?
    /// Who's involved besides me, by name: ["Maya", "Leo"]. Optional so older
    /// backups (without the key) still decode.
    var people: [String]?
    var note: String?
    /// Captured with "Don't send to AI": never sent to Claude, not even as context
    /// for later captures. Optional so older backups (without the key) still decode.
    var keepPrivate: Bool?
    /// When wait. should bring this back to me (undated and leftover things).
    var nextCheckAt: Date?
    /// How many resurfacing asks have passed without it getting done (see Resurfacing).
    var resurfaceCount: Int = 0
    /// Repeats ("every Tuesday", "the 1st of every month"). Only the next one is an
    /// item; finishing or skipping it makes the one after. See Logic/Repeats.swift.
    var repeatRule: RepeatRule?
    /// The first item of a repeating series; every later one carries it.
    var seriesId: String?
    /// A real deadline ("due Sunday 11:59 PM"), separate from when I'll do it. The gym
    /// and the plants never have one; homework and work projects do. See Deadlines.
    var dueAt: Date?
    /// School or work; nil = personal.
    var area: Area?
    /// A work session booked for this deadline item's id ("Work on: Bio homework").
    var sessionFor: String?
    /// The reminders I picked for this one; nil = whatever my planning style gives
    /// (see Logic/Reminders.swift). Mine only: never shared with friends.
    var reminders: ReminderChoice?
    /// "Keep reminding me": every this many minutes (15, 30 or 60) until I answer.
    /// Nil = off.
    var keepReminding: Int?
    /// Can't go / didn't go, kept on my calendar crossed out (36.1, 36.5). Its status is
    /// dropped, so it's off Home and gets no reminders; only the calendar shows it.
    var crossedOut: Bool?

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var completedAt: Date?
    /// Set when deleted. Deleted items stay in the database (hidden) so the
    /// delete can sync to the backup.
    var deletedAt: Date?
}

extension Item {
    /// On the calendar: anything not dropped, and dropped events kept crossed out.
    var showsOnCalendar: Bool { deletedAt == nil && (status != .dropped || crossedOut == true) }
}

// Sync state lives in a `needsSync` column only: it is never part of the
// struct, so it never travels to the server. See ItemStore+Sync.
extension Item: FetchableRecord, PersistableRecord {}

/// Which reminders one item gets: the night before (in the evening check-in) and
/// heads-ups this many minutes before (0 = at the time).
struct ReminderChoice: Codable, Equatable, Hashable {
    var nightBefore: Bool
    var minutesBefore: [Int]
}

/// How precise an item's time is. Plans are often vague on purpose.
enum TimePrecision: String, Codable {
    /// No date at all ("sometime").
    case none
    /// A day, no time ("Saturday").
    case day
    /// A day plus a rough part of it ("Saturday afternoon").
    case partOfDay
    /// A specific time ("Tue 11:00").
    case exact
    /// A span of days ("this weekend", a trip).
    case range
}

enum PartOfDay: String, Codable, CaseIterable, Identifiable {
    case morning, afternoon, evening, night

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Used only for ordering within a day.
    var sortHour: Int {
        switch self {
        case .morning: return 9
        case .afternoon: return 13
        case .evening: return 18
        case .night: return 21
        }
    }
}

/// History of everything that happened to an item. Powers the done list now,
/// pattern insights later.
struct ItemEvent: Identifiable, Codable, FetchableRecord, PersistableRecord {
    enum Kind: String, Codable {
        case created, edited, done, dropped, reopened, rescheduled, deleted
    }

    var id: String = UUID().uuidString
    var itemId: String
    var kind: Kind
    var at: Date = Date()
    var detail: String?
}

// MARK: - Time helpers

extension Item {
    /// The first and last calendar day this item touches, or nil if undated.
    func daySpan(in calendar: Calendar) -> (first: Date, last: Date)? {
        guard timePrecision != .none, let startAt else { return nil }
        let first = calendar.startOfDay(for: startAt)
        if timePrecision == .range, let endAt {
            return (first, max(first, calendar.startOfDay(for: endAt)))
        }
        return (first, first)
    }

    /// Ordering within a day: all-day things first, then by (rough) time.
    func sortDate(in calendar: Calendar) -> Date {
        guard let startAt else { return .distantFuture }
        let day = calendar.startOfDay(for: startAt)
        switch timePrecision {
        case .exact:
            return startAt
        case .partOfDay:
            let hour = partOfDay?.sortHour ?? 12
            return calendar.date(byAdding: .hour, value: hour, to: day) ?? day
        case .day, .range, .none:
            return day
        }
    }

    func isOverdue(now: Date, calendar: Calendar) -> Bool {
        guard status == .open || status == .waiting,
              let span = daySpan(in: calendar) else { return false }
        return span.last < calendar.startOfDay(for: now)
    }

    /// Moves the item to tomorrow, keeping its kind of time
    /// (an 11:00 stays 11:00, a weekend stays two days long).
    func movedToTomorrow(now: Date, calendar: Calendar) -> Item {
        var item = self
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today

        switch timePrecision {
        case .none, .day:
            item.timePrecision = .day
            item.startAt = tomorrow
            item.endAt = nil
        case .partOfDay:
            item.startAt = tomorrow
            item.endAt = nil
        case .exact:
            guard let start = startAt else { break }
            let time = calendar.dateComponents([.hour, .minute], from: start)
            let newStart = calendar.date(
                bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: tomorrow) ?? tomorrow
            if let end = endAt {
                item.endAt = newStart.addingTimeInterval(end.timeIntervalSince(start))
            }
            item.startAt = newStart
        case .range:
            let span = daySpan(in: calendar)
            let length = span.map { calendar.dateComponents([.day], from: $0.first, to: $0.last).day ?? 0 } ?? 0
            item.startAt = tomorrow
            item.endAt = calendar.date(byAdding: .day, value: length, to: tomorrow)
        }
        return item
    }
}
