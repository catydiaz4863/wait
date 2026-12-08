import Foundation

/// Gentle things wait. notices from my history (ItemEvents), shown one at a time on
/// Home. Never a guilt trip: a thing I keep moving gets kind options, and good
/// news is only ever good news. Pure logic, unit-tested.
enum Patterns {
    struct Insight: Identifiable, Equatable {
        enum Kind: Equatable {
            /// I keep moving this; offer to pick a time, make it smaller, or let it go.
            case keepsMoving(Item, times: Int)
            /// The weekday I finish the most on.
            case bestDay(weekday: String, count: Int)
            /// More done this week than last.
            case goodWeek(thisWeek: Int, lastWeek: Int)
            /// A routine of mine (see Routines): "Remember it" saves `memory`; with a
            /// `repeatItem`, "Make it repeat" makes that upcoming plan repeat every few weeks.
            case learned(memory: String, repeatItem: Item?, every: Int?)
        }

        /// Stable per situation, so "Got it" hides it until something changes.
        let id: String
        let kind: Kind
        let title: String
        let message: String
        let systemImage: String

        /// Good news only: nothing to decide.
        var isNews: Bool {
            switch kind {
            case .keepsMoving, .learned: return false
            case .bestDay, .goodWeek: return true
            }
        }
    }

    /// Moves wait. made on its own, or that only undid something, aren't mine.
    static let notMyMoves: Set<String> = ["auto", "picked a time", "undo"]
    static let movesToNotice = 3
    static let lookBackDays = 60

    /// Most useful first: something to decide on, then good news.
    static func insights(items: [Item], events: [ItemEvent], memories: [Memory] = [],
                         now: Date, calendar: Calendar) -> [Insight] {
        keepsMoving(items: items, events: events, now: now, calendar: calendar)
            + Effort.insights(items: items, moves: moveCounts(events: events, now: now, calendar: calendar),
                              memories: memories, now: now, calendar: calendar)
            + Routines.regulars(items, memories: memories, now: now, calendar: calendar)
            + Routines.thenUsually(items, memories: memories, now: now, calendar: calendar)
            + Routines.usualDays(items, memories: memories, now: now, calendar: calendar)
            + [goodWeek(items: items, now: now, calendar: calendar),
               bestDay(items: items, now: now, calendar: calendar)].compactMap { $0 }
    }

    /// Open things I've moved 3+ times in the last 60 days, most moved first.
    static func keepsMoving(items: [Item], events: [ItemEvent], now: Date, calendar: Calendar) -> [Insight] {
        let moves = moveCounts(events: events, now: now, calendar: calendar)
        return items
            .filter { ($0.status == .open || $0.status == .waiting) && $0.deletedAt == nil }
            .compactMap { item -> (Item, Int)? in
                guard let times = moves[item.id], times >= movesToNotice else { return nil }
                return (item, times)
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title < $1.0.title }
            .map { item, times in
                Insight(
                    id: "moved-\(item.id)-\(times)",
                    kind: .keepsMoving(item, times: times),
                    title: "\u{201C}\(item.title)\u{201D} keeps moving",
                    message: "You've moved it \(times) times. That happens. Want to pick a time you'll keep, "
                        + "or let it go?",
                    systemImage: "arrow.triangle.2.circlepath")
            }
    }

    /// How many times I moved each item in the last 60 days (not wait.'s own moves).
    static func moveCounts(events: [ItemEvent], now: Date, calendar: Calendar) -> [String: Int] {
        let since = calendar.date(byAdding: .day, value: -lookBackDays, to: now) ?? now
        var moves: [String: Int] = [:]
        for event in events where event.kind == .rescheduled && event.at >= since && event.at <= now
            && !notMyMoves.contains(event.detail ?? "") {
            moves[event.itemId, default: 0] += 1
        }
        return moves
    }

    /// The weekday with the most done in the last 4 weeks, once there's enough to tell
    /// (12+ done) and it clearly leads (a third more than the next day).
    static func bestDay(items: [Item], now: Date, calendar: Calendar) -> Insight? {
        let since = calendar.date(byAdding: .day, value: -28, to: now) ?? now
        let done = completions(items, from: since, to: now)
        guard done.count >= 12 else { return nil }
        var byWeekday: [Int: Int] = [:]
        for date in done { byWeekday[calendar.component(.weekday, from: date), default: 0] += 1 }
        let ranked = byWeekday.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        guard let best = ranked.first else { return nil }
        let runnerUp = ranked.dropFirst().first?.value ?? 0
        guard Double(best.value) >= Double(runnerUp) * 4 / 3, best.value > runnerUp else { return nil }
        let name = calendar.weekdaySymbols[best.key - 1]
        let week = calendar.component(.weekOfYear, from: now)
        return Insight(
            id: "bestday-\(best.key)-\(calendar.component(.yearForWeekOfYear, from: now))-\(week)",
            kind: .bestDay(weekday: name, count: best.value),
            title: "\(name)s are your day",
            message: "You've finished \(best.value) things on \(name)s in the last 4 weeks, more than any other day. "
                + "Good day for the bigger stuff.",
            systemImage: "sparkles")
    }

    /// Done in the last 7 days vs the 7 before, when it's up and there's something to celebrate (5+).
    static func goodWeek(items: [Item], now: Date, calendar: Calendar) -> Insight? {
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: now) ?? now
        let thisWeek = completions(items, from: weekAgo, to: now).count
        let lastWeek = completions(items, from: twoWeeksAgo, to: weekAgo).count
        guard thisWeek >= 5, thisWeek > lastWeek else { return nil }
        return Insight(
            id: "week-\(calendar.component(.yearForWeekOfYear, from: now))-\(calendar.component(.weekOfYear, from: now))",
            kind: .goodWeek(thisWeek: thisWeek, lastWeek: lastWeek),
            title: "\(thisWeek) things done this week",
            message: lastWeek == 0 ? "That's a real run. Nice." : "Up from \(lastWeek) the week before. Nice.",
            systemImage: "chart.line.uptrend.xyaxis")
    }

    private static func completions(_ items: [Item], from start: Date, to end: Date) -> [Date] {
        items.compactMap { item in
            guard item.status == .done, item.deletedAt == nil, let at = item.completedAt,
                  at > start, at <= end else { return nil }
            return at
        }
    }
}
