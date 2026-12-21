import Foundation

/// To-dos (49): wait. only picks a clock time when I ask ("✨ Find me a time").
extension ItemStore {
    /// The same to-do at the first free stretch: on its day if it has one, else in the
    /// next week. Nil when nothing is free (or it already has a time).
    func withFoundTime(_ item: Item, now: Date = Date(), calendar: Calendar = .current) -> Item? {
        var asked = item
        // Slotting only looks for undated to-dos that matter; I asked, so it does.
        asked.importance = .must
        guard var found = Slotting.scheduled(asked, among: itemsWithWork(now: now, calendar: calendar),
                                             hours: dayHours(now: now), now: now, calendar: calendar) else { return nil }
        found.importance = item.importance
        found.updatedAt = now
        return found
    }
}
