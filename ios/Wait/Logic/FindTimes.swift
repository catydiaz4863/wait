import Foundation

/// "Find times", a few at a time: never every to-do at once. Pick a few (the 3 that
/// matter most come ticked) and roughly when, or "✨ You decide" for the top 3 over the
/// next month. Pure logic, unit-tested.
enum FindTimes {
    /// How many come ticked, and how many "You decide" places.
    static let topCount = 3
    /// "You decide" looks this far ahead.
    static let monthDays = 30
    /// Said "Don't ask next time" to You decide. Only on this phone.
    static let skipAskKey = "findTimesSkipAsk"

    enum When: Hashable {
        case thisWeek, nextWeek, thisMonth
        case day(Date)

        var label: String {
            switch self {
            case .thisWeek: "This week"
            case .nextWeek: "Next week"
            case .thisMonth: "This month"
            case .day: "Pick a day"
            }
        }
    }

    /// The days "Roughly when?" means, from today. Next week starts on the coming Monday.
    static func days(_ when: When, now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        func run(from start: Date, count: Int) -> [Date] {
            (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        }
        switch when {
        case .thisWeek:
            return run(from: today, count: Slotting.searchDays)
        case .nextWeek:
            let weekday = calendar.component(.weekday, from: today)  // 1 = Sunday
            let untilMonday = (9 - weekday) % 7 == 0 ? 7 : (9 - weekday) % 7
            guard let monday = calendar.date(byAdding: .day, value: untilMonday, to: today) else { return [] }
            return run(from: monday, count: 7)
        case .thisMonth:
            return run(from: today, count: monthDays)
        case .day(let date):
            let day = calendar.startOfDay(for: date)
            return day < today ? [] : [day]
        }
    }

    /// The ones that matter most first (must, money, set, due soon), then the rest in order.
    static func ranked(_ needing: [Item], now: Date, calendar: Calendar) -> [Item] {
        let important = needing.filter { HomeFocus.isImportant($0, now: now, calendar: calendar) }
        return important + needing.filter { item in !important.contains { $0.id == item.id } }
    }

    /// The ones that come ticked.
    static func top(_ needing: [Item], now: Date, calendar: Calendar) -> [Item] {
        Array(ranked(needing, now: now, calendar: calendar).prefix(topCount))
    }

    /// A time for each, in my free time, each one busy for the next. A to-do that already
    /// has a day keeps it; the rest go where "Roughly when?" says. Nothing is saved here.
    static func plan(
        _ picked: [Item], when: When, among items: [Item], hours: Slotting.Window, now: Date, calendar: Calendar
    ) -> [Item] {
        Slotting.scheduleAll(picked.map { ($0, PickThree.estimate($0)) }, among: items, hours: hours,
                             within: days(when, now: now, calendar: calendar), now: now, calendar: calendar)
    }
}

extension FindTimes {
    /// "Change" on a planned time: up to 3 other free starts, on the days it could go,
    /// around everything else in the plan.
    static func alternatives(
        for original: Item, planned: [Item], when: When, among items: [Item], hours: Slotting.Window,
        now: Date, calendar: Calendar
    ) -> [Date] {
        guard let picked = planned.first(where: { $0.id == original.id }), let start = picked.startAt else { return [] }
        let today = calendar.startOfDay(for: now)
        let ownDays = original.timePrecision != .none
            && (original.daySpan(in: calendar).map { $0.last >= today } ?? false)
        let (days, window) = ownDays
            ? Slotting.searchDays(for: original, hours: hours, now: now, calendar: calendar)
            : (FindTimes.days(when, now: now, calendar: calendar), hours)
        let others = items.filter { $0.id != original.id } + planned.filter { $0.id != original.id }
        return Slotting.options(minutes: PickThree.estimate(original), days: days, window: window, among: others,
                                count: 3, except: [start], now: now, calendar: calendar)
    }

    /// The plan with one time changed.
    static func move(_ id: String, to start: Date, in planned: [Item]) -> [Item] {
        planned.map { item in
            guard item.id == id, let old = item.startAt, let end = item.endAt else { return item }
            var moved = item
            moved.startAt = start
            moved.endAt = start.addingTimeInterval(end.timeIntervalSince(old))
            return moved
        }
    }
}
