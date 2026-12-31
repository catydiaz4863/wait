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
        // Apple's crash reports from earlier runs come in through this.
        CrashReporter.shared.start()
        // The notification delegate must be set before launch finishes,
        // or actions tapped while the app was closed are never delivered.
        NotificationManager.shared.configure()
        // Chat replies that keep going if I leave the app: tells the server when I do.
        MainActor.assumeIsolated { ReplyWatch.shared.start() }
        // Buttons on the big lock-screen cards do what the notification buttons do.
        WaitCardButtons.handler = { itemID, action in await LiveCards.handle(itemID: itemID, action: action) }
        Task { @MainActor in LiveCards.shared.watchStartToken() }
        // My places: must exist at launch so iOS can deliver "arrived at the gym"
        // even when it relaunched wait. in the background for it.
        PlaceWatcher.shared.refresh()

        // Every change to items re-plans the brief, sweep, reminders and check-ins,
        // and goes up to the cloud backup.
        let store = ItemStore.shared
        store.onChange = { _ in
            // Re-planning is the heavy part, and it runs on the same thread as taps: it waits
            // a moment, so the tap shows first and a burst of changes re-plans once.
            Task { @MainActor in Replan.soon() }
            Task { @MainActor in SyncService.shared.syncSoon() }
            // Habit logs count for the challenges they're linked to.
            Task { @MainActor in if Challenges.shared.isShown { Challenges.shared.reconcileSoon() } }
        }
        store.runMaintenance()
        NotificationScheduler.shared.reschedule(items: store.items)
        // A new time zone (landing somewhere): re-plan briefs and check-ins for it.
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { _ in
            NSTimeZone.resetSystemTimeZone()
            MainActor.assumeIsolated {
                NotificationScheduler.shared.reschedule(items: ItemStore.shared.items)
            }
        }
        Task { @MainActor in await WakeUpCenter.shared.apply() }
        Task { await SyncService.shared.sync() }
        // Pushes from friends (invites, changes, nudges). Doesn't ask anything: it only
        // gets this phone's address; showing them uses the notification permission.
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await Friends.shared.registerPush(token: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("wait.: no push notifications: \(error.localizedDescription)")
    }

    /// A friend changed something or nudged: sync now, so it's already here when I look.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // "wait. replied": pick the reply up now, so it's already in the chat when I open it.
        if userInfo["source"] as? String == "chat" {
            Task { @MainActor in
                await ReplyWatch.shared.replyArrived(within: 20)
                completionHandler(.newData)
            }
            return
        }
        // "friends": something of theirs changed. "sync": I changed something on my other
        // phone (N6), so this one catches up and stops planning reminders for what's done.
        let source = userInfo["source"] as? String
        guard source == "friends" || source == "sync" else { return completionHandler(.noData) }
        Task { @MainActor in
            await SyncService.shared.sync()
            NotificationScheduler.shared.reschedule(items: ItemStore.shared.items)
            if source == "friends" {
                await Friends.shared.load()
                AppBadge.update()
            }
            completionHandler(.newData)
        }
    }
}

/// Re-plans reminders, widgets, lock screen cards and wake-ups once things settle, with
/// the latest items. A tap used to wait for all of it before the screen could update.
@MainActor
enum Replan {
    private static var pending: Task<Void, Never>?

    static func soon() {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let items = ItemStore.shared.items
            // Wake-ups follow their plans (moved, done, dropped).
            WakeUpCenter.shared.follow(items)
            NotificationScheduler.shared.reschedule(items: items)
        }
    }
}
