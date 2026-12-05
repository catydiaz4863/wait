import UIKit
import UserNotifications

/// Action identifiers for the check-in notification.
enum CheckInAction: String {
    case done = "WAIT_DONE"
    case tomorrow = "WAIT_TOMORROW"
    case drop = "WAIT_DROP"
    case note = "WAIT_NOTE"

    static func label(for identifier: String) -> String {
        switch identifier {
        case CheckInAction.done.rawValue: return "Done ✓"
        case CheckInAction.tomorrow.rawValue: return "Tomorrow"
        case CheckInAction.drop.rawValue: return "Dropped"
        case CheckInAction.note.rawValue: return "Note"
        case UNNotificationDefaultActionIdentifier: return "Opened app"
        case UNNotificationDismissActionIdentifier: return "Dismissed"
        default: return identifier
        }
    }
}

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    static let checkInCategory = "WAIT_CHECKIN"

    private let center = UNUserNotificationCenter.current()

    /// Called from `application(_:didFinishLaunchingWithOptions:)`.
    func configure() {
        center.delegate = self

        // No `.foreground` option: these run in the background without opening the app.
        // No `.authenticationRequired`: they work from the lock screen without unlocking.
        let done = UNNotificationAction(
            identifier: CheckInAction.done.rawValue, title: "Done ✓", options: [])
        let tomorrow = UNNotificationAction(
            identifier: CheckInAction.tomorrow.rawValue, title: "Tomorrow", options: [])
        let drop = UNNotificationAction(
            identifier: CheckInAction.drop.rawValue, title: "Drop it", options: [.destructive])
        let note = UNTextInputNotificationAction(
            identifier: CheckInAction.note.rawValue,
            title: "Add a note",
            options: [],
            textInputButtonTitle: "Save",
            textInputPlaceholder: "Blocked on…")

        let checkIn = UNNotificationCategory(
            identifier: Self.checkInCategory,
            actions: [done, tomorrow, drop, note],
            intentIdentifiers: [],
            options: [])

        center.setNotificationCategories([checkIn])
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func scheduleCheckIn(
        for item: SpikeItem,
        in seconds: TimeInterval,
        completion: (() -> Void)? = nil
    ) {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = "Did it happen?"
        content.sound = .default
        content.categoryIdentifier = Self.checkInCategory
        content.userInfo = ["itemID": item.id.uuidString]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(seconds, 1), repeats: false)
        let request = UNNotificationRequest(
            identifier: item.id.uuidString, content: content, trigger: trigger)

        center.add(request) { error in
            if let error {
                print("wait.: failed to schedule notification: \(error)")
            }
            completion?()
        }
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Show the banner even when the app is open, so every scenario can be tested.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// Runs when an action is tapped. If the app was closed, iOS launches it
    /// in the background just long enough to run this, then suspends it again.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            let userInfo = response.notification.request.content.userInfo
            guard
                let idString = userInfo["itemID"] as? String,
                let itemID = UUID(uuidString: idString)
            else {
                completionHandler()
                return
            }

            let note = (response as? UNTextInputNotificationResponse)?.userText
            let appState = Self.describe(UIApplication.shared.applicationState)
            let secondsSinceLaunch = Date().timeIntervalSince(AppDelegate.launchedAt)

            let updated = SpikeStore.shared.handle(
                actionID: response.actionIdentifier,
                itemID: itemID,
                note: note,
                appState: appState,
                secondsSinceLaunch: secondsSinceLaunch)

            // "Tomorrow" reschedules from the background (1 minute in the spike),
            // proving we can schedule new notifications without opening the app.
            if response.actionIdentifier == CheckInAction.tomorrow.rawValue, let updated {
                self.scheduleCheckIn(for: updated, in: SpikeStore.tomorrowDelay) {
                    DispatchQueue.main.async { completionHandler() }
                }
            } else {
                completionHandler()
            }
        }
    }

    private static func describe(_ state: UIApplication.State) -> String {
        switch state {
        case .active: return "active"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
    }
}
