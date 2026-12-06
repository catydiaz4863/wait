import Foundation

/// How a habit is going, counted by the week so any days work and a missed day
/// never "breaks" anything. Pure logic, unit-tested.
///
/// - This week: days done out of the weekly goal ("2 of 3").
/// - Strength: grows with every good week and only dips a little after a slow
///   one, so a bad week can't undo a month. It maps to a stage, 🌱 to ⭐.
/// - Weeks on track: "5 of the last 8 weeks · 3 in a row". Never says 0.
/// - All time: every day I've done it. Only ever goes up.
enum Habits {
    enum Stage: Int, CaseIterable, Comparable {
        case starting, building, gettingThere, routine, habit

        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }

        /// The strength each stage starts at.
        var from: Double {
            switch self {
            case .starting: return 0
            case .building: return 0.15
            case .gettingThere: return 0.4
            case .routine: return 0.65
            case .habit: return 0.85
            }
        }

        static func of(_ strength: Double) -> Stage {
            allCases.last { strength >= $0.from } ?? .starting
        }

        var emoji: String {
            switch self {
            case .starting: return "🌱"
            case .building: return "🌿"
            case .gettingThere: return "🪴"
            case .routine: return "🌳"
            case .habit: return "⭐"
            }
        }

        var title: String {
            switch self {
            case .starting: return "Just starting"
            case .building: return "Building"
            case .gettingThere: return "Getting there"
            case .routine: return "Part of your routine"
            case .habit: return "It's a habit"
            }
        }
    }

    struct Progress: Equatable {
        /// Days done this week, and the goal.
        let thisWeek: Int
        let target: Int
        let doneToday: Bool
        /// 0…1.
        let strength: Double
        let stage: Stage
        /// Out of the last `weeksCounted` weeks (at most 8), how many hit the goal.
        let weeksOnTrack: Int
        let weeksCounted: Int
        let inARow: Int
        let allTime: Int
        /// One encouraging line about this week.
        let message: String

        var isDoneForTheWeek: Bool { thisWeek >= target }

        /// "On track 5 of the last 8 weeks · 3 in a row". Nil until there's something good to say.
        var onTrackText: String? {
            guard weeksCounted > 0, weeksOnTrack > 0 else { return nil }
            if weeksOnTrack == weeksCounted {
                return weeksCounted == 1 ? "On track 1 week so far" : "On track \(weeksCounted) weeks in a row"
            }
            let text = "On track \(weeksOnTrack) of the last \(weeksCounted) weeks"
            return inARow >= 2 ? text + " · \(inARow) in a row" : text
        }
    }

    /// How far a week moves strength toward how it went: more for good weeks than slow ones.
    static let upStep = 0.25
    static let downStep = 0.1
    static let weeksShown = 8

    static func progress(_ habit: Habit, days: Set<String>, now: Date, calendar: Calendar) -> Progress {
        let target = min(max(habit.perWeek, Habit.perWeekRange.lowerBound), Habit.perWeekRange.upperBound)
        let todayKey = dayKey(now, calendar: calendar)
        let done = days.filter { $0 <= todayKey }  // keys sort like dates
        let thisWeekStart = weekStart(now, calendar: calendar)

        // Days done per week, from the first week the habit existed (or was logged) to now.
        var perWeek: [Date: Int] = [:]
        for key in done {
            guard let date = date(fromKey: key, calendar: calendar) else { continue }
            perWeek[weekStart(date, calendar: calendar), default: 0] += 1
        }
        let createdWeek = weekStart(habit.createdAt, calendar: calendar)
        let firstWeek = min(createdWeek, perWeek.keys.min() ?? createdWeek, thisWeekStart)
        var weeks: [(start: Date, done: Int)] = []
        var week = firstWeek
        while week <= thisWeekStart {
            weeks.append((week, perWeek[week] ?? 0))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }

        func ratio(_ done: Int) -> Double { min(Double(done) / Double(target), 1) }
        func met(_ done: Int) -> Bool { done >= target }

        // Strength. The week I started and the week in progress only ever help:
        // I might have started on a Friday, and this week isn't over yet.
        var strength = 0.0
        for week in weeks {
            let r = ratio(week.done)
            let partial = week.start == thisWeekStart || week.start == createdWeek
            if r > strength {
                strength += upStep * (r - strength)
            } else if !partial {
                strength += downStep * (r - strength)
            }
        }

        // Weeks on track: finished weeks, plus this one once it's met. The week I
        // started counts only if I met it.
        let eligible = weeks.filter { week in
            if week.start == thisWeekStart || week.start == createdWeek { return met(week.done) }
            return true
        }
        let recent = Array(eligible.suffix(weeksShown))
        let inARow = recent.reversed().prefix(while: { met($0.done) }).count

        let thisWeek = weeks.last?.done ?? 0
        let finished = weeks.dropLast()
        let lastWeek = finished.last?.done
        return Progress(
            thisWeek: thisWeek, target: target, doneToday: done.contains(todayKey),
            strength: strength, stage: .of(strength),
            weeksOnTrack: recent.filter { met($0.done) }.count, weeksCounted: recent.count, inARow: inARow,
            allTime: done.count,
            message: message(thisWeek: thisWeek, target: target, lastWeek: lastWeek,
                             best: finished.count >= 2 ? finished.map { $0.done }.max() : nil))
    }

    /// Always something kind: a win, a comparison that went up, or what's left.
    static func message(thisWeek: Int, target: Int, lastWeek: Int?, best: Int?) -> String {
        if thisWeek >= target {
            return target >= 7 ? "Every day this week 🌟" : "Done for this week. Anything more is a bonus."
        }
        if let best, best > 0, thisWeek > best { return "Your best week yet." }
        if let lastWeek, thisWeek > lastWeek {
            let more = thisWeek - lastWeek
            return "\(more) more \(more == 1 ? "day" : "days") than last week."
        }
        if thisWeek == 0 { return "New week. Any day counts." }
        let left = target - thisWeek
        return "\(left) more this week, any \(left == 1 ? "day" : "days")."
    }

    // MARK: - Wins, across all habits

    struct Summary: Equatable {
        /// Check-ins this week, all habits together.
        let thisWeek: Int
        /// Habits whose goal is met this week.
        let onTrack: Int
        let habits: Int
        /// Every check-in ever. Only goes up.
        let allTime: Int
        /// At 🌳 or ⭐.
        let routines: Int
        let madeHabits: Int
    }

    static func summary(_ progresses: [Progress]) -> Summary {
        Summary(
            thisWeek: progresses.reduce(0) { $0 + $1.thisWeek },
            onTrack: progresses.filter(\.isDoneForTheWeek).count,
            habits: progresses.count,
            allTime: progresses.reduce(0) { $0 + $1.allTime },
            routines: progresses.filter { $0.stage == .routine }.count,
            madeHabits: progresses.filter { $0.stage == .habit }.count)
    }

    // MARK: - Days and weeks

    /// The local day as "2026-12-09".
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Midnight at the start of a "2026-12-09" day.
    static func date(fromKey key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func weekStart(_ date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The days of this week, first weekday first, up to today.
    static func daysThisWeek(now: Date, calendar: Calendar) -> [Date] {
        let start = weekStart(now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.filter { $0 <= today }
    }
}
