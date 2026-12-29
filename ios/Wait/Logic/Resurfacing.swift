import Foundation

/// How often things come back. Starting guesses; tune after living with it (PRD §5.5).
struct ResurfaceRules {
    /// Nice-to-haves: days until ask #1, ask #2, and the final "Keep or drop?".
    var niceIntervals = [7, 14, 14]
    /// After the final ask goes unanswered this long, it's dropped quietly.
    var finalGraceDays = 2
    /// "Keep it" on the final ask restarts with this longer gap.
    var keepRestartDays = 28
    var mustEvery = 3
    var waitingEvery = 3
    var moneyEvery = 7
    /// A dated must that's been carried over this many days gets its own "Still on?".
    var overdueMustAfter = 3
    /// Resurfacing asks arrive at lunchtime, away from the brief and sweep.
    var hour = 12
    var minute = 30

    /// Yours, from the setup questions.
    static var standard: ResurfaceRules { SetupAnswers.current().resurfaceRules }

    var lastNiceAsk: Int { niceIntervals.count - 1 }
}

/// Decides what happens to things that aren't done. Pure logic, unit-tested.
/// `maintain` runs whenever the app wakes up, so time-based rules
/// ("no answer = dropped") apply even though iOS can't run code on a timer.
enum Resurfacing {
    /// Which resurfacing rule applies to an item right now.
    enum Track: Equatable {
        /// Upcoming dated things, or anything done/dropped.
        case none
        case nice
        case must
        case waiting
        case money
        /// A dated must that has passed and is being carried over.
        case overdueMust
    }

    struct Change: Equatable {
        let item: Item
        let event: ItemEvent.Kind
    }

    static func track(for item: Item, now: Date, calendar: Calendar) -> Track {
        guard item.status == .open || item.status == .waiting else { return .none }
        // Waiting on someone: "Still waiting?" every few days once its day (if any) passed.
        if Missed.isWaiting(item) {
            if item.daySpan(in: calendar) != nil || item.dueAt != nil,
               !Missed.dayPassed(item, now: now, calendar: calendar) { return .none }
            return .waiting
        }
        // Dated things never resurface: before their day they're just coming up, and
        // once it passes they stay on it, not done, with no asks (Missed shows them
        // once, the day after).
        if item.daySpan(in: calendar) != nil { return .none }
        // A deadline has its own nudges (the evening before, the morning of); a passed
        // one is let go like a passed day.
        if item.dueAt != nil { return .none }
        if item.kind == .money { return .money }
        if item.kind == .loop || item.status == .waiting { return .waiting }
        return item.importance == .must ? .must : .nice
    }

    // MARK: - Maintenance

    static func maintain(
        items: [Item],
        now: Date,
        rules: ResurfaceRules = .standard,
        calendar: Calendar = .current
    ) -> [Change] {
        items.compactMap { maintain($0, now: now, rules: rules, calendar: calendar) }
    }

    /// Brings one item's resurfacing state up to date. Idempotent: running it
    /// twice in a row changes nothing the second time.
    static func maintain(
        _ original: Item,
        now: Date,
        rules: ResurfaceRules = .standard,
        calendar: Calendar = .current
    ) -> Change? {
        // A repeating nice-to-have I didn't mark (trash night came and went): it just
        // moves on to the next one. Repeating musts (rent) wait for me like any must.
        if original.repeatRule != nil, original.importance == .nice, original.status == .open,
           original.isOverdue(now: now, calendar: calendar),
           let caughtUp = Repeats.caughtUp(original, now: now, calendar: calendar) {
            return Change(item: caughtUp, event: .rescheduled)
        }
        // A must on a day that passed days ago, and nobody said whether it happened (the
        // doctor's appointment three days ago): it didn't happen. It's marked so, still on
        // its day, instead of hanging around (H2). Repeating ones move on below instead.
        if original.repeatRule == nil, original.importance == .must,
           original.daySpan(in: calendar) != nil,
           Missed.isLetGo(original, now: now, calendar: calendar) {
            var item = original
            item.status = .dropped
            item.nextCheckAt = nil
            return Change(item: item, event: .dropped)
        }
        // A repeating must (rent) waits while Missed still shows it, then moves on to
        // the next one so the next month still comes.
        if original.repeatRule != nil, original.importance == .must,
           Missed.isLetGo(original, now: now, calendar: calendar),
           let caughtUp = Repeats.caughtUp(original, now: now, calendar: calendar) {
            return Change(item: caughtUp, event: .rescheduled)
        }

        var item = original
        var event: ItemEvent.Kind = .rescheduled
        let created = calendar.startOfDay(for: item.createdAt)

        switch track(for: item, now: now, calendar: calendar) {
        case .none:
            // Upcoming dated things don't resurface; clear leftovers from earlier states.
            if item.status == .open || item.status == .waiting {
                item.nextCheckAt = nil
                item.resurfaceCount = 0
            }

        case .nice where item.timePrecision != .none:
            // A missed nice-to-have: let go of the date, check back in a week.
            let missedDay = item.daySpan(in: calendar)?.last ?? created
            item.timePrecision = .none
            item.startAt = nil
            item.endAt = nil
            item.partOfDay = nil
            item.resurfaceCount = 0
            item.nextCheckAt = upcoming(
                slot(daysAfter: rules.niceIntervals[0], missedDay, rules, calendar), now: now, rules, calendar)

        case .nice:
            guard let scheduled = item.nextCheckAt else {
                item.nextCheckAt = upcoming(
                    slot(daysAfter: rules.niceIntervals[0], created, rules, calendar), now: now, rules, calendar)
                break
            }
            var next = scheduled
            while next < now {
                if item.resurfaceCount >= rules.lastNiceAsk {
                    // The final "Keep or drop?" went unanswered.
                    let deadline = calendar.date(byAdding: .day, value: rules.finalGraceDays, to: next) ?? next
                    if now >= deadline {
                        item.status = .dropped
                        item.nextCheckAt = nil
                        event = .dropped
                    }
                    break
                }
                item.resurfaceCount += 1
                next = slot(daysAfter: rules.niceIntervals[item.resurfaceCount],
                            calendar.startOfDay(for: next), rules, calendar)
                item.nextCheckAt = next
            }

        case .must:
            item.nextCheckAt = repeating(item.nextCheckAt, every: rules.mustEvery, from: created, now: now, rules, calendar)
        case .waiting:
            item.nextCheckAt = repeating(item.nextCheckAt, every: rules.waitingEvery, from: created, now: now, rules, calendar)
        case .money:
            item.nextCheckAt = repeating(item.nextCheckAt, every: rules.moneyEvery, from: created, now: now, rules, calendar)
        case .overdueMust:
            let lastDay = item.daySpan(in: calendar)?.last ?? created
            if let scheduled = item.nextCheckAt {
                item.nextCheckAt = advance(scheduled, every: rules.mustEvery, now: now, calendar)
            } else {
                item.nextCheckAt = upcoming(
                    slot(daysAfter: rules.overdueMustAfter, lastDay, rules, calendar), now: now, rules, calendar)
            }
        }

        return item == original ? nil : Change(item: item, event: event)
    }

    // MARK: - Answers from notifications

    /// "Not now" / "Still waiting" / "Not yet": push to the next check-in.
    static func notNow(_ item: Item, now: Date, rules: ResurfaceRules = .standard, calendar: Calendar = .current) -> Item {
        var item = item
        let today = calendar.startOfDay(for: now)
        switch track(for: item, now: now, calendar: calendar) {
        case .nice:
            item.resurfaceCount = min(item.resurfaceCount + 1, rules.lastNiceAsk)
            item.nextCheckAt = slot(daysAfter: rules.niceIntervals[item.resurfaceCount], today, rules, calendar)
        case .must, .overdueMust:
            item.nextCheckAt = slot(daysAfter: rules.mustEvery, today, rules, calendar)
        case .waiting:
            item.nextCheckAt = slot(daysAfter: rules.waitingEvery, today, rules, calendar)
        case .money:
            item.nextCheckAt = slot(daysAfter: rules.moneyEvery, today, rules, calendar)
        case .none:
            break
        }
        return item
    }

    /// "Keep it" on the final ask: start over, with a longer gap.
    static func keep(_ item: Item, now: Date, rules: ResurfaceRules = .standard, calendar: Calendar = .current) -> Item {
        var item = item
        item.resurfaceCount = 0
        item.nextCheckAt = slot(daysAfter: rules.keepRestartDays, calendar.startOfDay(for: now), rules, calendar)
        return item
    }

    // MARK: - Time helpers

    /// The resurfacing time (12:30) a number of days after a day.
    static func slot(daysAfter days: Int, _ day: Date, _ rules: ResurfaceRules, _ calendar: Calendar) -> Date {
        let target = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: day)) ?? day
        return calendar.date(bySettingHour: rules.hour, minute: rules.minute, second: 0, of: target) ?? target
    }

    /// The date itself if it's still ahead, otherwise the next 12:30 from now.
    private static func upcoming(_ date: Date, now: Date, _ rules: ResurfaceRules, _ calendar: Calendar) -> Date {
        if date > now { return date }
        let todaySlot = slot(daysAfter: 0, now, rules, calendar)
        return todaySlot > now ? todaySlot : slot(daysAfter: 1, now, rules, calendar)
    }

    private static func advance(_ date: Date, every days: Int, now: Date, _ calendar: Calendar) -> Date {
        var next = date
        while next < now {
            next = calendar.date(byAdding: .day, value: days, to: next) ?? now.addingTimeInterval(86_400)
        }
        return next
    }

    private static func repeating(
        _ scheduled: Date?, every days: Int, from created: Date, now: Date,
        _ rules: ResurfaceRules, _ calendar: Calendar
    ) -> Date {
        if let scheduled { return advance(scheduled, every: days, now: now, calendar) }
        return upcoming(slot(daysAfter: days, created, rules, calendar), now: now, rules, calendar)
    }
}
