import Foundation
import GRDB

/// What wait. notices from my history. See Logic/Patterns.swift.
extension ItemStore {
    private static let dismissedKey = "dismissedInsights"

    /// Insights I haven't waved off, most useful first.
    func insights(now: Date = Date(), calendar: Calendar = .current,
                  defaults: UserDefaults = .standard) -> [Patterns.Insight] {
        // Only moves matter here; Patterns picks the time window itself.
        let events = (try? database.dbQueue.read { db in
            try ItemEvent.filter(Column("kind") == ItemEvent.Kind.rescheduled.rawValue).fetchAll(db)
        }) ?? []
        let dismissed = Set(defaults.stringArray(forKey: Self.dismissedKey) ?? [])
        return Patterns.insights(items: items, events: events, now: now, calendar: calendar)
            .filter { !dismissed.contains($0.id) }
    }

    /// "Got it": hidden until the situation changes (moved again, a new week).
    func dismiss(_ insight: Patterns.Insight, defaults: UserDefaults = .standard) {
        var dismissed = defaults.stringArray(forKey: Self.dismissedKey) ?? []
        dismissed.append(insight.id)
        defaults.set(Array(dismissed.suffix(200)), forKey: Self.dismissedKey)
    }
}
