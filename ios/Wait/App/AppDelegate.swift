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

        // Every change to items re-plans the brief, sweep, reminders and check-ins.
        let store = ItemStore.shared
        store.onChange = { items in
            NotificationScheduler.shared.reschedule(items: items)
        }
        store.runMaintenance()
        NotificationScheduler.shared.reschedule(items: store.items)
        return true
    }
}
