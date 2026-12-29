import Foundation
import UserNotifications

/// Syncs the planner's output to iOS. Safe to call often: IDs are deterministic,
/// so re-adding replaces, and anything no longer planned is removed.
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    private let center = UNUserNotificationCenter.current()

    func reschedule(items: [Item], now: Date = Date(), completion: (() -> Void)? = nil) {
        let store = ItemStore.shared
        // Big cards on the lock screen follow the same changes.
        Task { @MainActor in LiveCards.shared.refresh(items: items) }
        // Home and lock screen widgets too.
        Task { @MainActor in WidgetPublisher.publish(items: items) }
        // Test mode leaves my real reminders as they are; leaving it re-plans them. The
        // big cards and widgets do show the sample week (for screenshots), and go back
        // to the real one when test mode is turned off.
        guard !store.isTesting else {
            completion?()
            return
        }
        // ⏰ Diary reminders (65.6), kept apart from the planner's.
        Task { @MainActor in DiaryNotifications.sync(now: now) }
        // 🏆 A challenge habit on my usual day, if I haven't logged it.
        Task { @MainActor in ChallengeNotifications.sync(now: now) }
        // Friends I share my free time with see the change (only busy or free).
        Task { @MainActor in FreeTimeShare.shared.refresh() }
        // Friends' events and occasions on my calendar, and invites still waiting on me (36.4).
        // (They live on the main thread; called from elsewhere, maybes get the usual ask.)
        let (invited, answers): (Set<String>, [AnswerNeeded]) = Thread.isMainThread
            ? MainActor.assumeIsolated {
                (Set(items.filter { PlanCalendar.isOccasion($0) || store.share(for: $0.id) != nil }.map(\.id)),
                 AnswerNeeded.current(now: now))
            }
            : ([], [])
        let planned = NotificationPlanner.plan(
            items: items, now: now, lists: store.lists, entries: store.entries, memories: store.memories,
            wakeUps: WakeUpCenter.itemIds(), schedules: store.typedSchedules,
            answered: KeepRemindingAnswers.answered(),
            phone: store.phoneEvents, phoneReminders: store.phoneAlerts,
            wrapWeekly: WrapSettings.frequency == .weeklyAndMonthly,
            wrapMonthly: WrapSettings.frequency != .off,
            invited: invited, answers: answers,
            workReminders: ScheduleNotes.reminders(for: store.typedSchedules),
            sayHi: true, links: store.links)
        // Plus nudges friends set for me, within iOS's limit on pending notifications.
        let nudges = ShareNudges.planned(shares: store.shares, items: items, now: now)
        let plan = nudges.isEmpty ? planned
            : Array((planned + nudges).sorted { $0.fireDate < $1.fireDate }.prefix(NotificationRules.standard.maxPending))
        let plannedIDs = Set(plan.map(\.id))
        let openItemIDs = Set(items.filter { $0.status == .open || $0.status == .waiting }.map(\.id))
            .union(answers.map(\.id))
        let prefix = NotificationPlanner.idPrefix

        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(prefix) && !plannedIDs.contains($0) }
            self.center.removePendingNotificationRequests(withIdentifiers: stale)

            let group = DispatchGroup()
            for planned in plan {
                group.enter()
                self.center.add(Self.request(for: planned)) { error in
                    if let error { print("wait.: failed to schedule \(planned.id): \(error)") }
                    group.leave()
                }
            }

            // Clear already-delivered notifications for things that are done or dropped,
            // so the lock screen doesn't ask about something already answered.
            group.enter()
            self.center.getDeliveredNotifications { delivered in
                let answered = delivered.compactMap { notification -> String? in
                    let request = notification.request
                    guard request.identifier.hasPrefix(prefix),
                          let itemID = request.content.userInfo["itemID"] as? String,
                          !openItemIDs.contains(itemID) else { return nil }
                    return request.identifier
                }
                self.center.removeDeliveredNotifications(withIdentifiers: answered)
                group.leave()
            }

            group.notify(queue: .main) { completion?() }
        }
    }

    /// Lab: send today's brief or tonight's sweep a few seconds from now, as it would look.
    func sendPreview(_ kind: PlannedNotification.Kind, items: [Item], in seconds: TimeInterval = 5) {
        let now = Date()
        let preview: PlannedNotification?
        switch kind {
        case .brief: preview = NotificationPlanner.brief(items: items, at: now)
        case .sweep: preview = NotificationPlanner.sweep(items: items, at: now)
        case .resurface:
            // The soonest upcoming spaced check-in, shown now.
            preview = items
                .filter { ($0.status == .open || $0.status == .waiting) && $0.nextCheckAt != nil }
                .sorted { $0.nextCheckAt! < $1.nextCheckAt! }
                .lazy
                .compactMap { NotificationPlanner.resurfacing($0, at: $0.nextCheckAt!, calendar: .current) }
                .first
        case .tomorrow: preview = NotificationPlanner.tomorrow(items: items, at: now)
        case .comeBack:
            let rules = NotificationRules.standard
            preview = NotificationPlanner.comeBack(today: Calendar.current.startOfDay(for: now), rules: rules, calendar: .current)
                .map { PlannedNotification(id: $0.id, kind: $0.kind, fireDate: now, title: $0.title, body: $0.body, itemID: nil) }
        case .due, .reminder, .checkIn, .shift, .keep, .maybe, .wrap, .answer: preview = nil
        }
        let planned = preview ?? PlannedNotification(
            id: "", kind: kind, fireDate: now,
            title: kind == .brief ? "Today · nothing yet" : (kind == .sweep ? "How'd today go?" : "No check-ins scheduled"),
            body: "(Nothing to report: this one would be skipped.)",
            itemID: nil)

        let content = Self.content(for: planned)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        center.add(UNNotificationRequest(identifier: "lab.preview.\(kind.rawValue)", content: content, trigger: trigger))
    }

    /// Lab: what's queued right now.
    func pending() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(NotificationPlanner.idPrefix) }
    }

    // MARK: - Building requests

    private static func request(for planned: PlannedNotification) -> UNNotificationRequest {
        // With the time zone in, it fires at that moment even after flying somewhere
        // else (3 PM in New York stays 12 PM in LA). Opening the app re-plans for the
        // new zone, so morning briefs move to the local morning.
        let parts = Calendar.current.dateComponents(
            [.timeZone, .year, .month, .day, .hour, .minute, .second], from: planned.fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: planned.id, content: content(for: planned), trigger: trigger)
    }

    private static func content(for planned: PlannedNotification) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = planned.title
        content.body = planned.body
        content.sound = .default
        content.threadIdentifier = planned.kind.rawValue
        if let group = planned.group {
            NotificationSettings.apply(NotificationSettings.current().level(for: group), to: content)
        }

        if planned.silent {
            content.sound = nil
            content.interruptionLevel = .passive
        }

        if let category = planned.category {
            content.categoryIdentifier = category.rawValue
        }
        if let itemID = planned.itemID {
            content.userInfo = ["source": "item", "itemID": itemID]
        } else if planned.kind == .sweep {
            content.userInfo = ["source": "sweep"]
        } else if planned.kind == .comeBack {
            content.userInfo = ["source": "comeBack"]
        } else if planned.kind == .wrap {
            content.userInfo = ["source": "wrap", "monthly": planned.id.contains(".month.")]
        }
        return content
    }
}
