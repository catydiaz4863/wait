import Foundation
import WidgetKit

/// Saves what the widgets show and asks them to redraw, only when it changed
/// (iOS limits how often widgets can redraw).
@MainActor
enum WidgetPublisher {
    private static var last: WaitWidgetData.Snapshot?

    static func publish(items: [Item]) {
        let store = ItemStore.shared
        var snapshot = WidgetFeed.snapshot(
            items: items, phone: store.phoneEvents, schedules: store.typedSchedules, now: Date(),
            accent: Int(ThemeSettings.shared.light.primary))
        // "made" changes every time: compare without it.
        var compare = snapshot
        compare.made = last?.made ?? snapshot.made
        guard compare != last else { return }
        snapshot.made = Date()
        last = snapshot
        WaitWidgetData.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Signed out or "Forget this phone": the widgets go blank.
    static func clear() {
        last = nil
        WaitWidgetData.save(.empty)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
