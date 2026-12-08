import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// When this process started. Used by the M1 spike to tell whether a
    /// notification action cold-launched the app in the background.
    static private(set) var launchedAt = Date()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AppDelegate.launchedAt = Date()
        // The notification delegate must be set before launch finishes,
        // or actions tapped while the app was closed are never delivered.
        NotificationManager.shared.configure()
        // My places: must exist at launch so iOS can deliver "arrived at the gym"
        // even when it relaunched wait. in the background for it.
        PlaceWatcher.shared.refresh()

        // Every change to items re-plans the brief, sweep, reminders and check-ins,
        // and goes up to the cloud backup.
        let store = ItemStore.shared
        store.onChange = { items in
            // Wake-ups follow their plans (moved, done, dropped).
            Task { @MainActor in WakeUpCenter.shared.follow(items) }
            NotificationScheduler.shared.reschedule(items: items)
            Task { @MainActor in SyncService.shared.syncSoon() }
        }
        store.runMaintenance()
        NotificationScheduler.shared.reschedule(items: store.items)
        Task { @MainActor in await WakeUpCenter.shared.apply() }
        Task { await SyncService.shared.sync() }
        return true
    }
}
