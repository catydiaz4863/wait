import Foundation
import UserNotifications

/// The red number on the app icon (N8): how many things are waiting on my answer.
/// Off unless I turn it on, so the icon never nags by default.
@MainActor
enum AppBadge {
    static let key = "appBadge.on"

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            update()
        }
    }

    /// Requests, invites and asks waiting on me, or nothing when it's off.
    static func update(now: Date = Date()) {
        let count = isOn
            ? InboxState.shared.entries(store: .shared, friends: .shared, now: now).count
            : 0
        UNUserNotificationCenter.current().setBadgeCount(count)
    }
}
