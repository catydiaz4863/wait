import Foundation

/// Scheduled nudges a friend set for me ("1 day before" a shared plan). The friend's
/// phone can't ring mine later, so this phone sets them as its own reminders.
enum ShareNudges {
    struct Choice: Identifiable {
        let minutes: Int
        let label: String
        var id: Int { minutes }
    }

    /// The choices offered when setting one: 1 week, 1 day, 2 hours before.
    static let choices: [Choice] = [
        Choice(minutes: 10_080, label: "1 week before"), Choice(minutes: 1_440, label: "1 day before"),
        Choice(minutes: 120, label: "2 hours before"),
    ]

    static func label(_ minutes: Int) -> String {
        choices.first { $0.minutes == minutes }?.label ?? "\(minutes) min before"
    }

    /// Reminders for the coming month, from what friends set on shared plans I'm going to.
    static func planned(
        shares: [Share], items: [Item], now: Date, rules: NotificationRules = .standard,
        calendar: Calendar = .current
    ) -> [PlannedNotification] {
        let horizon = now.addingTimeInterval(31 * 24 * 3600)
        var planned: [PlannedNotification] = []
        for share in shares where share.kind == .event && share.isGoing {
            guard let item = items.first(where: { $0.id == share.id }),
                  item.status == .open, item.deletedAt == nil,
                  let start = item.startAt, item.timePrecision != .none else { continue }
            // A day without a time: count from 9 in the morning.
            let anchor = item.timePrecision == .exact
                ? start
                : calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) ?? start
            let when = SharedEvent(item).whenText(calendar: calendar).map { " · \($0)" } ?? ""
            for nudge in share.nudgesForMe {
                for minutes in nudge.minutesBefore {
                    var fire = anchor.addingTimeInterval(-Double(minutes) * 60)
                    // Not in the middle of the night: at the end of quiet hours, if that's still before.
                    if rules.isQuiet(fire, calendar: calendar),
                       let morning = quietEnd(after: fire, rules: rules, calendar: calendar), morning < anchor {
                        fire = morning
                    }
                    guard fire > now, fire <= horizon else { continue }
                    planned.append(PlannedNotification(
                        id: "\(NotificationPlanner.idPrefix)nudge.\(share.id).\(nudge.from).\(minutes)",
                        kind: .reminder, fireDate: fire,
                        title: "👋 From \(nudge.fromName ?? "a friend")",
                        body: "Don't forget: \(item.title)\(when)",
                        itemID: item.id))
                }
            }
        }
        return planned.sorted { $0.fireDate < $1.fireDate }
    }

    private static func quietEnd(after date: Date, rules: NotificationRules, calendar: Calendar) -> Date? {
        let sameDay = calendar.date(bySettingHour: rules.quietEndHour, minute: rules.quietEndMinute, second: 0, of: date)
        if let sameDay, sameDay > date { return sameDay }
        guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
        return calendar.date(bySettingHour: rules.quietEndHour, minute: rules.quietEndMinute, second: 0, of: next)
    }
}
