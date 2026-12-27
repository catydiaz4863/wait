import Foundation
import UserNotifications

/// 🏆 One reminder for a challenge habit, only on my usual days, only if I haven't logged
/// it by the end of my usual time: "Gym day? Angel already went 👀". Set on the phone; it
/// can be turned off. Never "you missed".
enum ChallengeReminders {
    static let idPrefix = "challenge-reminder."
    static let offKey = "challengeRemindersOff"

    struct Reminder: Equatable {
        let id: String
        let challengeId: String
        let title: String
        let body: String
        let fireDate: Date
    }

    static var isOn: Bool {
        get { !UserDefaults.standard.bool(forKey: offKey) }
        set { UserDefaults.standard.set(!newValue, forKey: offKey) }
    }

    /// The next 7 days of them.
    static func planned(_ challenges: [Challenge], habits: [Habit], checkedDays: (Habit) -> Set<String>, me: String,
                        now: Date, calendar: Calendar) -> [Reminder] {
        var result: [Reminder] = []
        let today = calendar.startOfDay(for: now)
        for challenge in challenges where challenge.state == .on && challenge.status(of: me) == .in {
            guard let habitId = challenge.person(me)?.habit, let habit = habits.first(where: { $0.id == habitId }),
                  let start = habit.usualStart, var end = habit.usualEnd, let days = habit.usualDays, !days.isEmpty else { continue }
            if end <= start { end += 24 * 60 }  // past midnight
            let logged = checkedDays(habit)
            let others = challenge.joined.filter { $0.id != me }
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
                let key = Habits.dayKey(day, calendar: calendar)
                guard challenge.covers(key), days.contains(calendar.component(.weekday, from: day)), !logged.contains(key),
                      let fire = calendar.date(byAdding: .minute, value: end, to: day), fire > now else { continue }
                // Today I know who went already; later days just say who it's with.
                let went = others.filter { challenge.check($0.id, day: key) != nil }.map(\.name)
                let body = !went.isEmpty
                    ? "\(went.formatted(.list(type: .and))) already went 👀"
                    : others.isEmpty ? "It counts for \(challenge.title)." : "It counts for your challenge with \(others.map(\.name).formatted(.list(type: .and)))."
                result.append(Reminder(id: "\(idPrefix)\(challenge.id).\(key)", challengeId: challenge.id,
                                       title: "\(habit.emoji) \(habit.name) day?", body: body, fireDate: fire))
            }
        }
        return result
    }
}

/// Hands those reminders to iOS, replacing the old ones.
enum ChallengeNotifications {
    @MainActor
    static func sync(now: Date = Date()) {
        let store = ItemStore.shared
        let challenges = Challenges.shared
        guard !store.isTesting else { return }
        let planned = challenges.isShown && ChallengeReminders.isOn
            ? ChallengeReminders.planned(challenges.running, habits: store.habits, checkedDays: { store.checkedDays($0) },
                                         me: challenges.myId ?? "", now: now, calendar: .current)
            : []
        let ids = Set(planned.map(\.id))
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(ChallengeReminders.idPrefix) && !ids.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for reminder in planned {
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                content.threadIdentifier = "challenge:\(reminder.challengeId)"
                content.userInfo = ["source": "challenge", "groupId": "challenge:\(reminder.challengeId)"]
                let parts = Calendar.current.dateComponents([.timeZone, .year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
            }
        }
    }
}
