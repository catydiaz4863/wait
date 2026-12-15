import Foundation

/// Sends my busy times for the coming week (only start and end) while I share them with
/// at least one friend. Called when my plans change; sends only when something changed.
@MainActor
final class FreeTimeShare {
    static let shared = FreeTimeShare()

    private var lastSent: [[Int]]?
    private var lastSentAt: Date?
    private var pending: Task<Void, Never>?

    /// My busy times as friends would see them: plans, work and school hours, and my
    /// calendar only if I said it counts.
    func myBusy(now: Date = Date(), calendar: Calendar = .current) -> [FreeTime.Block] {
        let store = ItemStore.shared
        let end = now.addingTimeInterval(TimeInterval(FreeTime.days * 24 * 3600))
        var items = store.items + Schedules.busyItems(store.typedSchedules, from: now, to: end, calendar: calendar)
        if UserDefaults.standard.bool(forKey: FreeTime.countsCalendarKey) { items += store.phoneBusy }
        return FreeTime.busy(items, now: now, calendar: calendar)
    }

    /// Sends the latest, a moment later (so a burst of changes is one send).
    func refresh(force: Bool = false) {
        let friends = Friends.shared
        guard friends.isAvailable, friends.sharesFreeWithAnyone else { return }
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(force ? 0 : 3))
            guard !Task.isCancelled else { return }
            let wire = FreeTime.wire(myBusy())
            // Unchanged and sent in the last few hours: nothing to do.
            if !force, wire == lastSent, let at = lastSentAt, Date().timeIntervalSince(at) < 6 * 3600 { return }
            if await friends.uploadBusy(wire) {
                lastSent = wire
                lastSentAt = Date()
            }
        }
    }

    func reset() {
        pending?.cancel()
        lastSent = nil
        lastSentAt = nil
    }
}
