import Foundation

/// Notifications for friends' events and occasions (36.4). Pure: unit-tested.
/// - Answer needed: the invite itself comes from the server; if I still haven't answered,
///   one nudge 2 days before.
/// - Maybe: this week → the day before; within a month → a week before, then the day
///   before; further out → 2 weeks before, then the day before.
/// Long-press any of them for Yes · Maybe · Can't go.
enum RsvpNotes {
    /// When maybe reminders go off: 6 PM that many days before.
    static func maybeDaysBefore(start: Date, now: Date, calendar: Calendar) -> [Int] {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: start)).day ?? 0
        if days <= 7 { return [1] }
        if days <= 31 { return [7, 1] }
        return [14, 1]
    }

    /// "🤔 Still a maybe? Leo's party is tomorrow".
    static func maybe(_ item: Item, now: Date, calendar: Calendar) -> [PlannedNotification] {
        guard let start = item.startAt, start > now else { return [] }
        let day = calendar.startOfDay(for: start)
        var times: [(Int, Date)] = maybeDaysBefore(start: start, now: now, calendar: calendar).compactMap { before in
            calendar.date(byAdding: .day, value: -before, to: day)
                .flatMap { calendar.date(bySettingHour: 18, minute: 0, second: 0, of: $0) }
                .map { (before, $0) }
        }
        .filter { $0.1 > now && $0.1 < start }
        // Too late for the evening before: a last try 3 hours before.
        if times.isEmpty, item.timePrecision == .exact, start.addingTimeInterval(-3 * 3600) > now {
            times = [(0, start.addingTimeInterval(-3 * 3600))]
        }
        let time = item.timePrecision == .exact ? start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            : start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return times.map { before, at in
            PlannedNotification(
                id: "\(NotificationPlanner.idPrefix)maybe.\(item.id).\(before)",
                kind: .maybe,
                fireDate: at,
                title: "🤔 Still a maybe? \(item.title) is \(when(start, from: at, calendar: calendar))",
                body: "\(time). Going?",
                itemID: item.id,
                category: .rsvp)
        }
    }

    /// "⏳ Leo's waiting on you": 2 days before, at 6 PM, if I still haven't answered.
    static func nudges(_ answers: [AnswerNeeded], now: Date, calendar: Calendar) -> [PlannedNotification] {
        answers.compactMap { answer in
            guard let start = answer.item.startAt,
                  let before = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: start)),
                  let at = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: before),
                  at > now, at < start else { return nil }
            return PlannedNotification(
                id: "\(NotificationPlanner.idPrefix)answer.\(answer.id)",
                kind: .answer,
                fireDate: at,
                title: "⏳ \(answer.title) is in 2 days",
                body: "\(answer.hostName) is waiting on your answer. Going?",
                itemID: answer.id,
                category: .rsvp)
        }
    }

    /// "tomorrow", "in a week", "in 2 weeks", "this weekend", "on Thu".
    static func when(_ start: Date, from date: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: start)).day ?? 0
        if days == 7 { return "in a week" }
        if days == 14 { return "in 2 weeks" }
        return NotificationPlanner.maybeWhen(start, from: date, calendar: calendar)
    }

    /// Which invite a notification is about, from its item id: a stand-in
    /// ("answer-share-…", "answer-plan-…") or the item on my calendar.
    @MainActor
    static func source(forItem itemID: String) -> AnswerNeeded.Source? {
        let share = AnswerNeeded.prefix + "share-"
        let plan = AnswerNeeded.prefix + "plan-"
        if itemID.hasPrefix(share) { return .share(String(itemID.dropFirst(share.count))) }
        if itemID.hasPrefix(plan) { return .plan(String(itemID.dropFirst(plan.count))) }
        if let found = SharedPlans.shared.plan(forItem: itemID) { return .plan(found.id) }
        if ItemStore.shared.share(for: itemID) != nil { return .share(itemID) }
        return nil
    }
}
