import Foundation
import UserNotifications

/// ⏰ Diary reminders (65.6) handed to iOS: the next week of them, each replaced when
/// planned again and removed once that day has something or the reminder is off.
enum DiaryNotifications {
    static func sync(now: Date = Date()) {
        let store = ItemStore.shared
        guard !store.isTesting else { return }
        let planned = DiaryReminders.planned(lists: store.lists, entries: store.entries, now: now,
                                             calendar: .current, reminder: { DiaryReminder.get($0) })
        let ids = Set(planned.map(\.id))
        let done = Diary.days(store.entries, calendar: .current)
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(DiaryReminders.idPrefix) && !ids.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for reminder in planned {
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                content.threadIdentifier = "diary"
                content.userInfo = ["source": "diary", "listId": reminder.listId]
                let parts = Calendar.current.dateComponents(
                    [.timeZone, .year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
            }
        }
        // One already on the lock screen for a day that now has something: answered.
        center.getDeliveredNotifications { delivered in
            let answered = delivered.map(\.request.identifier).filter { id in
                guard id.hasPrefix(DiaryReminders.idPrefix), let day = id.split(separator: ".").last else { return false }
                return done.contains(String(day))
            }
            center.removeDeliveredNotifications(withIdentifiers: answered)
        }
    }
}
