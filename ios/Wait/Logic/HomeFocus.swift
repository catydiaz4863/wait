import Foundation

/// What Home puts first, so I don't have to sort everything myself. How much it
/// organizes follows "How do you plan?" (Setup): by-the-hour planners get their whole
/// day by the hour, everyone else a short folded Today. Pure, unit-tested.
enum HomeFocus {
    /// Today shows this many before "Show all" (except by the hour: all of it).
    static let todayRows = 5
    /// "Coming up" shows this many.
    static let comingUpRows = 5
    /// "Too much? Talk it through" shows from this many to-dos for today (or overdue).
    static let busyDay = 6

    /// Worth "⭐ Something that matters": a must-do, money, a can't-miss plan, something overdue
    /// or due in the next 2 days. Watering the plants or laundry aren't.
    static func isImportant(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        guard item.deletedAt == nil, item.status == .open || item.status == .waiting else { return false }
        if item.importance == .must || item.kind == .money || item.firmness == .locked { return true }
        if let due = item.dueAt, due < now.addingTimeInterval(2 * 24 * 60 * 60) { return true }
        if isOverdue(item, now: now, calendar: calendar) { return true }
        return false
    }

    /// A to-do whose day already passed, or whose due date did.
    static func isOverdue(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        if let due = item.dueAt, due < now { return true }
        guard item.kind != .plan, let start = item.startAt, item.timePrecision != .none else { return false }
        return start < calendar.startOfDay(for: now)
    }

    /// "⭐ Something that matters" in What should I do?: the important thing that fits
    /// before my next plan, skipping what I said "Another one" to. Nil: nothing important.
    static func doThisNow(
        _ items: [Item], skipping: Set<String> = [], now: Date, hours: Slotting.Window, calendar: Calendar
    ) -> PickThree.Pick? {
        // Plans stay in so the time until the next one is still known.
        // Not something from days ago that I let go (yesterday's still counts).
        let important = items.filter {
            ($0.kind == .plan || isImportant($0, now: now, calendar: calendar))
                && !Missed.isLetGo($0, now: now, calendar: calendar)
        }
        return PickThree.picks(important, time: .auto, energy: .okay, skipping: skipping,
                               now: now, hours: hours, calendar: calendar).first
    }

    /// "Then: Stats: Discussion post · due 23:59": the next thing due today, after Up next.
    static func thenDue(_ items: [Item], after next: Item?, now: Date, calendar: Calendar) -> Item? {
        items
            .filter { item in
                guard item.id != next?.id, item.deletedAt == nil, item.status == .open,
                      let due = item.dueAt else { return false }
                return due > now && calendar.isDate(due, inSameDayAs: now)
            }
            .min { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
    }

    /// Due dates and plans after today, soonest first: one quiet "Coming up" list.
    static func comingUp(due: [Item], plans: [Item]) -> [Item] {
        var seen = Set<String>()
        return (due + plans)
            .filter { seen.insert($0.id).inserted }
            .sorted { (date($0) ?? .distantFuture) < (date($1) ?? .distantFuture) }
    }

    /// When it happens or is due.
    static func date(_ item: Item) -> Date? { item.dueAt ?? item.startAt }
}
