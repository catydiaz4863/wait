import Foundation
import GRDB

/// What wait. notices from my history. See Logic/Patterns.swift.
extension ItemStore {
    private static let dismissedKey = "dismissedInsights"

    /// Insights I haven't waved off, most useful first.
    func insights(now: Date = Date(), calendar: Calendar = .current,
                  defaults: UserDefaults = .standard) -> [Patterns.Insight] {
        // Only moves matter here; Patterns picks the time window itself.
        let events = moveEvents()
        let dismissed = Set(defaults.stringArray(forKey: Self.dismissedKey) ?? [])
        return Patterns.insights(items: items, events: events, now: now, calendar: calendar)
            .filter { !dismissed.contains($0.id) }
    }

    /// How many times I moved each item lately (for "You've moved this 4 times now").
    func moveCounts(now: Date = Date(), calendar: Calendar = .current) -> [String: Int] {
        Patterns.moveCounts(events: moveEvents(), now: now, calendar: calendar)
    }

    /// Heads-up lines for what a capture just added or moved. See RealityCheck.
    func realityCheck(_ result: CaptureResult, now: Date = Date(), calendar: Calendar = .current) -> [RealityCheck.Note] {
        let touched = result.created + result.changes
            .filter { $0.kind == .rescheduled || $0.kind == .edited }
            .map(\.after)
        guard !touched.isEmpty else { return [] }
        let movedIds = Set(result.changes.filter { $0.kind == .rescheduled }.map(\.after.id))
        let moves = moveCounts(now: now, calendar: calendar).filter { movedIds.contains($0.key) }
        let current = touched.map { item in items.first { $0.id == item.id } ?? item }
        return RealityCheck.notes(for: current, among: items, moves: moves, hours: dayHours(now: now),
                                  now: now, calendar: calendar)
    }

    private func moveEvents() -> [ItemEvent] {
        (try? database.dbQueue.read { db in
            try ItemEvent.filter(Column("kind") == ItemEvent.Kind.rescheduled.rawValue).fetchAll(db)
        }) ?? []
    }

    /// "Got it": hidden until the situation changes (moved again, a new week).
    func dismiss(_ insight: Patterns.Insight, defaults: UserDefaults = .standard) {
        var dismissed = defaults.stringArray(forKey: Self.dismissedKey) ?? []
        dismissed.append(insight.id)
        defaults.set(Array(dismissed.suffix(200)), forKey: Self.dismissedKey)
    }
}
