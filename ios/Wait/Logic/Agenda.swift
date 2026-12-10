import Foundation

/// Sorts items into the agenda's sections. Pure logic, no UI, so it's unit-tested.
/// Every open item lands in exactly one section.
struct Agenda {
    struct DayGroup: Identifiable {
        let day: Date
        let items: [Item]
        var id: Date { day }
    }

    /// Overdue (carried over) + anything happening today.
    var today: [Item] = []
    var doneToday: [Item] = []
    /// The next 7 days after today, grouped by day.
    var upcoming: [DayGroup] = []
    /// Undated open loops and money ("waiting & owed").
    var waiting: [Item] = []
    /// Undated to-dos and plans.
    var anytime: [Item] = []
    /// Undated things with a deadline after today, soonest due first ("Due soon").
    /// Due today or already past, they're in Today instead.
    var due: [Item] = []
    /// Dated beyond the next 7 days.
    var later: [Item] = []
    /// Completed in the last 7 days. A rolling count: it never drops to zero overnight.
    var doneThisWeek = 0

    /// Today, split for the home screen: plans and things with a time (the day's
    /// schedule), and everything else (a checklist, carried-over things first).
    var todaySchedule: [Item] = []
    var todayTodos: [Item] = []

    /// Dated plans after today, soonest first (no limit on how far ahead).
    var upcomingPlans: [Item] {
        (upcoming.flatMap(\.items) + later).filter { $0.kind == .plan }
    }

    /// Everything dated after today, plans and to-dos, soonest first.
    var upcomingAll: [Item] {
        upcoming.flatMap(\.items) + later
    }

    /// Dated to-dos after today, soonest first.
    var upcomingTodos: [Item] {
        (upcoming.flatMap(\.items) + later).filter { $0.kind != .plan }
    }

    var isEmpty: Bool {
        today.isEmpty && doneToday.isEmpty && upcoming.isEmpty
            && waiting.isEmpty && anytime.isEmpty && later.isEmpty && due.isEmpty
    }

    static func build(from items: [Item], now: Date, calendar: Calendar = .current) -> Agenda {
        var agenda = Agenda()
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let horizon = calendar.date(byAdding: .day, value: 8, to: today) ?? today
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        var byDay: [Date: [Item]] = [:]

        for item in items {
            switch item.status {
            case .dropped:
                continue
            case .done:
                if let completed = item.completedAt {
                    if calendar.isDate(completed, inSameDayAs: now) {
                        agenda.doneToday.append(item)
                    }
                    if completed > weekAgo && completed <= now {
                        agenda.doneThisWeek += 1
                    }
                }
                continue
            case .open, .waiting:
                break
            }

            // Its day passed: it stays on that day (the calendar), not done. Today never
            // fills up with it; Home's Missed card shows it the day after.
            if Missed.isPast(item, now: now, calendar: calendar) { continue }
            // Waiting on someone past its day: with the other things I'm waiting on.
            if Missed.isWaiting(item), Missed.dayPassed(item, now: now, calendar: calendar) {
                agenda.waiting.append(item)
                continue
            }

            guard let span = item.daySpan(in: calendar) else {
                if let dueAt = item.dueAt {
                    if dueAt < tomorrow { agenda.today.append(item) } else { agenda.due.append(item) }
                    continue
                }
                if item.kind == .loop || item.kind == .money || item.status == .waiting {
                    agenda.waiting.append(item)
                } else {
                    agenda.anytime.append(item)
                }
                continue
            }

            if span.first < tomorrow {
                // Today, or a range that includes today.
                agenda.today.append(item)
            } else if span.first < horizon {
                byDay[span.first, default: []].append(item)
            } else {
                agenda.later.append(item)
            }
        }

        let byTime: (Item, Item) -> Bool = { a, b in
            let da = a.sortDate(in: calendar), db = b.sortDate(in: calendar)
            if da != db { return da < db }
            if (a.firmness == .locked) != (b.firmness == .locked) { return a.firmness == .locked }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        let mustFirstThenNewest: (Item, Item) -> Bool = { a, b in
            if a.importance != b.importance { return a.importance == .must }
            return a.createdAt > b.createdAt
        }

        agenda.today.sort { a, b in
            let overdueA = a.isOverdue(now: now, calendar: calendar)
            let overdueB = b.isOverdue(now: now, calendar: calendar)
            if overdueA != overdueB { return overdueA }
            return byTime(a, b)
        }
        agenda.doneToday.sort { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        agenda.upcoming = byDay.keys.sorted().map { DayGroup(day: $0, items: byDay[$0]!.sorted(by: byTime)) }
        agenda.waiting.sort(by: mustFirstThenNewest)
        agenda.anytime.sort(by: mustFirstThenNewest)
        agenda.due.sort { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        agenda.later.sort(by: byTime)

        for item in agenda.today {
            let scheduled = !item.isOverdue(now: now, calendar: calendar)
                && (item.kind == .plan || [.exact, .partOfDay, .range].contains(item.timePrecision))
            if scheduled {
                agenda.todaySchedule.append(item)
            } else {
                agenda.todayTodos.append(item)
            }
        }
        return agenda
    }
}
