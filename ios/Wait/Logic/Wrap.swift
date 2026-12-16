import Foundation

/// "Your wrap": a week or month in a few fun cards, and a vibe that's always a
/// compliment, never a guilt trip. Worked out on the phone from my own items; nothing
/// is sent anywhere. Pure, so it's tested.
enum Wrap {
    enum Vibe: String, Codable, CaseIterable {
        case social, home, hustler, scholar, selfCare, explorer, balancer, comeback

        var emoji: String {
            switch self {
            case .social: return "🦋"
            case .home: return "🏡"
            case .hustler: return "💼"
            case .scholar: return "📚"
            case .selfCare: return "🧘"
            case .explorer: return "🗺️"
            case .balancer: return "⚖️"
            case .comeback: return "🔥"
            }
        }

        var name: String {
            switch self {
            case .social: return "Social Butterfly"
            case .home: return "Home Hero"
            case .hustler: return "The Hustler"
            case .scholar: return "The Scholar"
            case .selfCare: return "Self-Care Pro"
            case .explorer: return "The Explorer"
            case .balancer: return "The Balancer"
            case .comeback: return "Comeback Kid"
            }
        }

        /// What it means, for the list of all the vibes.
        var detail: String {
            switch self {
            case .social: return "Lots of plans with people"
            case .home: return "Chores and errands, handled"
            case .hustler: return "Work-heavy. Don't forget to rest 🫶"
            case .scholar: return "School and study sessions"
            case .selfCare: return "Habits and me time"
            case .explorer: return "New places"
            case .balancer: return "A bit of everything"
            case .comeback: return "Way more than last time"
            }
        }

        /// The line under the reveal.
        func why(_ stats: Stats) -> String {
            switch self {
            case .social: return "\(stats.withPeople) plans with people. Your people love you."
            case .home: return "\(stats.done) things handled. Home's running smooth."
            case .hustler: return "\(stats.work) work things. Proud of you. Now rest a little 🫶"
            case .scholar: return "\(stats.school) school things. Big brain energy."
            case .selfCare: return "\(stats.habitDays) habit check-ins. Taking care of you."
            case .explorer: return "\(stats.newPlaces) new places. Look at you go."
            case .balancer: return "A little of everything. That's the dream."
            case .comeback: return "Way more than last time. Iconic."
            }
        }
    }

    enum Bonus: String, Codable {
        case earlyBird, nightOwl
        var label: String { self == .earlyBird ? "☀️ Early Bird" : "🌙 Night Owl" }
    }

    enum Period: Equatable {
        case week(start: Date)
        case month(start: Date)

        var start: Date {
            switch self {
            case .week(let start), .month(let start): return start
            }
        }

        func end(calendar: Calendar) -> Date {
            switch self {
            case .week(let start): return calendar.date(byAdding: .day, value: 7, to: start) ?? start
            case .month(let start): return calendar.date(byAdding: .month, value: 1, to: start) ?? start
            }
        }

        func previous(calendar: Calendar) -> Period {
            switch self {
            case .week(let start): return .week(start: calendar.date(byAdding: .day, value: -7, to: start) ?? start)
            case .month(let start): return .month(start: calendar.date(byAdding: .month, value: -1, to: start) ?? start)
            }
        }

        /// "Dec 7 – 13" / "December".
        func label(calendar: Calendar) -> String {
            switch self {
            case .week(let start):
                let last = calendar.date(byAdding: .day, value: 6, to: start) ?? start
                var style = Date.FormatStyle().month(.abbreviated).day()
                style.timeZone = calendar.timeZone
                var day = Date.FormatStyle().day()
                day.timeZone = calendar.timeZone
                let sameMonth = calendar.component(.month, from: start) == calendar.component(.month, from: last)
                return "\(start.formatted(style)) – \(sameMonth ? last.formatted(day) : last.formatted(style))"
            case .month(let start):
                var style = Date.FormatStyle().month(.wide)
                style.timeZone = calendar.timeZone
                return start.formatted(style)
            }
        }

        var key: String {
            switch self {
            case .week(let start): return "w\(Int(start.timeIntervalSince1970))"
            case .month(let start): return "m\(Int(start.timeIntervalSince1970))"
            }
        }
    }

    struct Stats: Equatable {
        var done = 0
        var plans = 0
        var withPeople = 0
        var work = 0
        var school = 0
        var personalTodos = 0
        var habitDays = 0
        var newPlaces = 0
        var topPerson: (name: String, times: Int)?
        var topPlace: String?
        /// 1 = Sunday.
        var busiestWeekday: Int?
        var bonus: Bonus?

        var isEmpty: Bool { done == 0 && plans == 0 && habitDays == 0 }

        static func == (a: Stats, b: Stats) -> Bool {
            a.done == b.done && a.plans == b.plans && a.withPeople == b.withPeople && a.work == b.work
                && a.school == b.school && a.personalTodos == b.personalTodos && a.habitDays == b.habitDays
                && a.newPlaces == b.newPlaces && a.topPerson?.name == b.topPerson?.name
                && a.topPerson?.times == b.topPerson?.times && a.topPlace == b.topPlace
                && a.busiestWeekday == b.busiestWeekday && a.bonus == b.bonus
        }
    }

    struct Result: Equatable {
        var period: Period
        var stats: Stats
        var vibe: Vibe
        var last: Vibe?
    }

    // MARK: - Periods

    /// The week that just ended (Monday to Sunday). On Sunday evening, it's this week.
    static func lastWeek(before now: Date, calendar: Calendar) -> Period {
        let monday = WaitWidgetData.monday(of: now, calendar: calendar)
        let isSunday = calendar.component(.weekday, from: now) == 1
        return .week(start: isSunday ? monday : calendar.date(byAdding: .day, value: -7, to: monday) ?? monday)
    }

    static func lastMonth(before now: Date, calendar: Calendar) -> Period {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        return .month(start: calendar.date(byAdding: .month, value: -1, to: first) ?? first)
    }

    // MARK: - Stats

    static func stats(
        _ period: Period, items: [Item], habitChecks: [HabitCheck] = [], now: Date, calendar: Calendar
    ) -> Stats {
        let start = period.start
        let end = min(period.end(calendar: calendar), now)
        func inside(_ date: Date?) -> Bool { date.map { $0 >= start && $0 < end } ?? false }

        let done = items.filter { $0.status == .done && inside($0.completedAt) }
        // Plans that happened: in the period, not dropped, already started.
        let plans = items.filter { $0.kind == .plan && $0.status != .dropped && inside($0.startAt) }
        let all = Array(Dictionary((done + plans).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values)

        var stats = Stats()
        stats.done = done.count
        stats.plans = plans.count
        stats.withPeople = plans.filter { !($0.people ?? []).isEmpty }.count
        stats.work = all.filter { $0.area == .work }.count
        stats.school = all.filter { $0.area == .school }.count
        stats.personalTodos = done.filter { $0.kind != .plan && ($0.area ?? .personal) == .personal }.count
        stats.habitDays = habitChecks.filter { check in
            guard check.deletedAt == nil, let day = Habits.date(fromKey: check.day, calendar: calendar) else { return false }
            return day >= calendar.startOfDay(for: start) && day < end
        }.count

        // People and places, by how often.
        let people = plans.flatMap { $0.people ?? [] }
        if let top = Dictionary(grouping: people, by: { $0 }).max(by: { $0.value.count < $1.value.count }), top.value.count >= 2 {
            stats.topPerson = (top.key, top.value.count)
        }
        let places = plans.compactMap { $0.place?.name ?? $0.location }.filter { !$0.isEmpty }
        if let top = Dictionary(grouping: places, by: { $0 }).max(by: { $0.value.count < $1.value.count }) {
            stats.topPlace = top.key
        }
        let before = Set(items.filter { ($0.startAt ?? .distantFuture) < start }
            .compactMap { $0.place?.name ?? $0.location })
        stats.newPlaces = Set(places).subtracting(before).count

        // The busiest day of the week.
        let days = all.compactMap { $0.completedAt ?? $0.startAt }.map { calendar.component(.weekday, from: $0) }
        if let top = Dictionary(grouping: days, by: { $0 }).max(by: { $0.value.count < $1.value.count }), top.value.count >= 2 {
            stats.busiestWeekday = top.key
        }

        // When I get stuff done: mostly before 10, or mostly after 9 PM.
        let hours = done.compactMap { $0.completedAt }.map { calendar.component(.hour, from: $0) }
        if hours.count >= 4 {
            if Double(hours.filter { $0 < 10 }.count) / Double(hours.count) >= 0.5 { stats.bonus = .earlyBird }
            else if Double(hours.filter { $0 >= 21 }.count) / Double(hours.count) >= 0.4 { stats.bonus = .nightOwl }
        }
        return stats
    }

    // MARK: - The vibe

    static func vibe(_ stats: Stats, last: Stats?) -> Vibe {
        // Way more than last time (and last time wasn't nothing): that's the headline.
        if let last, last.done >= 3, stats.done >= 2 * last.done, stats.done >= 8 { return .comeback }
        let scores: [(Vibe, Double)] = [
            (.social, Double(stats.withPeople) * 2),
            (.hustler, Double(stats.work) * 1.2),
            (.scholar, Double(stats.school) * 1.2),
            (.explorer, Double(stats.newPlaces) * 2.5),
            (.selfCare, Double(stats.habitDays) * 0.6),
            (.home, Double(stats.personalTodos)),
        ]
        let sorted = scores.sorted { $0.1 > $1.1 }
        guard let top = sorted.first, top.1 >= 4 else { return .balancer }
        // Neck and neck: a bit of everything.
        if sorted.count > 1, sorted[1].1 >= top.1 * 0.85 { return .balancer }
        return top.0
    }

    static func result(
        _ period: Period, items: [Item], habitChecks: [HabitCheck] = [], now: Date, calendar: Calendar
    ) -> Result {
        let stats = stats(period, items: items, habitChecks: habitChecks, now: now, calendar: calendar)
        let before = period.previous(calendar: calendar)
        let lastStats = Self.stats(before, items: items, habitChecks: habitChecks, now: now, calendar: calendar)
        let lastBefore = Self.stats(before.previous(calendar: calendar), items: items, habitChecks: habitChecks,
                                    now: now, calendar: calendar)
        return Result(
            period: period, stats: stats, vibe: vibe(stats, last: lastStats),
            last: lastStats.isEmpty ? nil : vibe(lastStats, last: lastBefore))
    }

    /// "Thursday".
    static func weekdayName(_ weekday: Int, calendar: Calendar) -> String {
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }
}
