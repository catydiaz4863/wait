import Foundation

/// Sends my busy times for the coming week while any friend can see them. Only as much
/// as the most anyone sees: "Work"/"School" on shifts only if a friend sees work and
/// school, plan names only if a friend sees Everything (and only plans made in wait.,
/// never phone calendar events). Called when my plans change; sends only on a change.
@MainActor
final class FreeTimeShare {
    static let shared = FreeTimeShare()

    private var lastSent: [FreeTime.Wire]?
    private var lastSentAt: Date?
    private var pending: Task<Void, Never>?

    /// "Phone calendar counts as busy": on unless I turned it off.
    static var calendarCounts: Bool {
        UserDefaults.standard.object(forKey: FreeTime.countsCalendarKey) as? Bool ?? true
    }

    /// My busy times as friends could see them: plans (named), work and school shifts
    /// (labeled), timed to-dos and my phone calendar (just busy).
    func myBusy(now: Date = Date(), calendar: Calendar = .current) -> [FreeTime.Block] {
        let store = ItemStore.shared
        return Self.busy(items: store.items, schedules: store.typedSchedules,
                  phone: Self.calendarCounts ? store.phoneBusy : [], now: now, calendar: calendar)
    }

    nonisolated static func busy(
        items: [Item], schedules: [Schedule], phone: [Item], now: Date, calendar: Calendar
    ) -> [FreeTime.Block] {
        let end = now.addingTimeInterval(TimeInterval(FreeTime.days * 24 * 3600))
        var blocks = FreeTime.busy(items.filter { $0.kind != .plan } + phone, now: now, calendar: calendar)
        for plan in items where plan.kind == .plan {
            let title = plan.title.trimmingCharacters(in: .whitespacesAndNewlines)
            blocks += FreeTime.busy([plan], now: now, calendar: calendar).map {
                FreeTime.Block(start: $0.start, end: $0.end, kind: .plan, title: title.isEmpty ? nil : String(title.prefix(60)))
            }
        }
        for shift in Schedules.blocks(schedules, from: now, to: end, calendar: calendar) {
            let start = max(shift.start, now), stop = min(shift.end, end)
            guard stop > start else { continue }
            blocks.append(FreeTime.Block(start: start, end: stop, kind: shift.area == .school ? .school : .work))
        }
        return FreeTime.merged(blocks)
    }

    /// Sends the latest, a moment later (so a burst of changes is one send).
    func refresh(force: Bool = false) {
        let friends = Friends.shared
        guard friends.isAvailable, friends.sharesFreeWithAnyone else { return }
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(force ? 0 : 3))
            guard !Task.isCancelled else { return }
            let wire = FreeTime.wire(myBusy(), level: friends.mostIShare)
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
