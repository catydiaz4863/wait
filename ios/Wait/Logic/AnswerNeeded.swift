import Foundation

/// Invites I haven't answered yet (36.1, 36.3): a friend's event, or an occasion whose
/// day is decided. They show on the calendar as an outline ("⏳ ANSWER") and on Home
/// as "Answer needed", but they aren't on my list until I say yes or maybe, so they
/// get no reminders and never count as busy. Pure: unit-tested.
struct AnswerNeeded: Identifiable, Equatable {
    enum Source: Equatable {
        /// A friend's event (the share's id).
        case share(String)
        /// An occasion (the plan's id).
        case plan(String)
    }

    let source: Source
    let title: String
    let hostId: String
    let hostName: String
    /// A stand-in plan for the calendar, never saved.
    let item: Item

    var id: String { item.id }

    /// Stand-ins start with this, so a tap opens the answer sheet instead of the editor.
    static let prefix = "answer-"
    static func isStandIn(_ item: Item) -> Bool { item.id.hasPrefix(prefix) }

    /// Unanswered and not over yet, soonest first.
    @MainActor
    static func all(shares: [Share], plans: [SharedPlan], now: Date, calendar: Calendar) -> [AnswerNeeded] {
        var out: [AnswerNeeded] = []
        for share in shares where share.kind == .event && share.isInvited {
            guard let event = share.event else { continue }
            var item = event.newItem
            item.id = prefix + "share-" + share.id
            guard !isOver(item, now: now, calendar: calendar) else { continue }
            let host = share.inviter
            out.append(AnswerNeeded(source: .share(share.id), title: event.title, hostId: host?.id ?? share.createdBy,
                                    hostName: host?.displayName ?? "A friend", item: item))
        }
        for plan in plans where plan.state == .decided && !plan.isHost && plan.me.rsvp == nil {
            guard var item = PlanCalendar.item(for: plan) else { continue }
            item.id = prefix + "plan-" + plan.id
            guard !isOver(item, now: now, calendar: calendar) else { continue }
            out.append(AnswerNeeded(source: .plan(plan.id), title: plan.fullTitle, hostId: plan.host.id,
                                    hostName: plan.host.name, item: item))
        }
        return out.sorted { ($0.item.startAt ?? .distantFuture) < ($1.item.startAt ?? .distantFuture) }
    }

    /// Past its end (or its day, without a time).
    static func isOver(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        guard let start = item.startAt else { return false }
        if item.timePrecision == .exact { return (item.endAt ?? start) < now }
        let lastDay = item.endAt ?? start
        return calendar.startOfDay(for: lastDay) < calendar.startOfDay(for: now)
    }

    /// "Sat 5 PM · Leo invited you".
    func detail(now: Date, calendar: Calendar) -> String {
        var parts: [String] = []
        if let start = item.startAt {
            let day = calendar.isDate(start, inSameDayAs: now) ? "Today"
                : calendar.isDate(start, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now) ?? now) ? "Tomorrow"
                : AddDraft.chipLabel(start, calendar: calendar).components(separatedBy: " ").first ?? ""
            parts.append(item.timePrecision == .exact ? "\(day) \(AddDraft.timeLabel(start, calendar: calendar))" : day)
        }
        parts.append("\(hostName) invited you")
        return parts.joined(separator: " · ")
    }
}

@MainActor
extension AnswerNeeded {
    /// What's waiting on me right now, from the invites and occasions this phone knows.
    static func current(now: Date = Date()) -> [AnswerNeeded] {
        all(shares: ItemStore.shared.shares, plans: SharedPlans.shared.plans, now: now, calendar: .current)
    }
}
