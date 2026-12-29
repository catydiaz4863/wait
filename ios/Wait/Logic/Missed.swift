import Foundation

/// Things whose day passed and that I never said happened. Today stays today: they
/// never pile into it. The day after, Home shows them in one small card (and the
/// evening debrief lists them); musts for a few days. After that they're let go
/// quietly: still on their day in the calendar, never asked about again. A must that
/// wasn't answered by then is marked as didn't happen (Resurfacing, H2).
enum Missed {
    /// Musts are shown this many days after their day; everything else only the day after.
    static let mustDays = 3
    /// "Let it go" on the card: not shown again.
    static let letGoKey = "missedLetGo"

    /// Still open (mine to do, not waiting on someone), and its day or due date is
    /// before today.
    static func isPast(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        guard item.deletedAt == nil, item.status == .open, item.kind != .loop else { return false }
        return dayPassed(item, now: now, calendar: calendar)
    }

    /// Its day, or its due date when it has no day, is before today.
    static func dayPassed(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        let today = calendar.startOfDay(for: now)
        if let span = item.daySpan(in: calendar) { return span.last < today }
        if let due = item.dueAt { return due < today }
        return false
    }

    /// Waiting on someone (a loop, or something I marked waiting).
    static func isWaiting(_ item: Item) -> Bool {
        item.kind == .loop || item.status == .waiting
    }

    /// Past, and still recent enough to show: yesterday, or within `mustDays` for a must.
    static func stillShows(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        guard isPast(item, now: now, calendar: calendar) else { return false }
        let last = item.daySpan(in: calendar)?.last ?? calendar.startOfDay(for: item.dueAt ?? now)
        let daysAgo = calendar.dateComponents([.day], from: last, to: calendar.startOfDay(for: now)).day ?? 0
        return daysAgo <= (item.importance == .must ? mustDays : 1)
    }

    /// Past and too old to show: let go quietly.
    static func isLetGo(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        isPast(item, now: now, calendar: calendar) && !stillShows(item, now: now, calendar: calendar)
    }

    /// What the card and the debrief show: musts first, then the most recent.
    static func items(_ items: [Item], now: Date, calendar: Calendar, letGo: Set<String> = []) -> [Item] {
        items
            .filter { !letGo.contains($0.id) && stillShows($0, now: now, calendar: calendar) }
            .sorted { a, b in
                if a.importance != b.importance { return a.importance == .must }
                return a.sortDate(in: calendar) > b.sortDate(in: calendar)
            }
    }

    static func letGoIds(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: letGoKey) ?? [])
    }

    static func letGo(_ id: String, _ defaults: UserDefaults = .standard) {
        var ids = letGoIds(defaults)
        ids.insert(id)
        defaults.set(Array(ids.suffix(300)), forKey: letGoKey)
    }
}
