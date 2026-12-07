import Foundation

/// Habits of mine wait. picks up from what I've done (done plans and to-dos, which
/// the evening debrief marks too). No location history: only my own schedule.
///
/// - "After dinner with Angel, you usually go for drinks" (one thing, then another, same day)
/// - "Brunch with Ana happens about every 2 weeks" (a plan that comes back on its own)
/// - "You usually do groceries on Sundays" (the same day each time)
///
/// Each becomes an Insight with "Remember it" (a memory the chat can use) and, for
/// regulars I have coming up, "Make it repeat". Pure logic, unit-tested.
enum Routines {
    static let lookBackDays = 120
    /// Times something has to happen before wait. calls it a pattern.
    static let minTimes = 3

    // MARK: - What a plan is

    /// What kind of outing it is: "dinner", "drinks", "coffee"… from the title (English
    /// or Spanish) or the place, else nil.
    static func activity(_ item: Item, calendar: Calendar) -> String? {
        let title = " " + normalized(item.title) + " "
        let words: [(String, [String])] = [
            ("brunch", ["brunch"]),
            ("breakfast", ["breakfast", "desayuno"]),
            ("lunch", ["lunch", "almuerzo"]),
            ("dinner", ["dinner", "cena", "cenar"]),
            ("drinks", ["drinks", "drink", "cocktails", "cocktail", "beers", "beer", "bar", "copas", "tragos", "chelas", "happy hour"]),
            ("coffee", ["coffee", "cafe", "cafecito"]),
            ("dessert", ["dessert", "ice cream", "helado", "postre"]),
            ("a movie", ["movie", "movies", "cine", "pelicula"]),
            ("the gym", ["gym", "workout"]),
            ("a walk", ["walk", "caminar"]),
        ]
        for (name, keys) in words where keys.contains(where: { title.contains(" \($0) ") }) {
            return name
        }
        switch item.place?.category ?? "" {
        case "bar", "brewery", "winery", "distillery": return "drinks"
        case "café", "bakery": return "coffee"
        case "restaurant":
            guard let hour = hour(of: item, calendar: calendar) else { return nil }
            return hour < 11 ? "brunch" : hour < 16 ? "lunch" : "dinner"
        case "movie theater": return "a movie"
        default: return nil
        }
    }

    /// When in the day it happened (exact time, or the middle of "evening"…).
    static func hour(of item: Item, calendar: Calendar) -> Int? {
        guard let start = item.startAt else { return nil }
        switch item.timePrecision {
        case .exact: return calendar.component(.hour, from: start)
        case .partOfDay:
            switch item.partOfDay {
            case .morning: return 9
            case .afternoon: return 14
            case .evening: return 19
            case .night: return 22
            case nil: return nil
            }
        default: return nil
        }
    }

    /// Things that happened lately: done, or plans whose time passed (not dropped).
    /// Repeating things are already a routine, so they're left out.
    static func happened(_ items: [Item], now: Date, calendar: Calendar) -> [Item] {
        let since = calendar.date(byAdding: .day, value: -lookBackDays, to: now) ?? now
        return items.filter { item in
            guard item.deletedAt == nil, item.repeatRule == nil, let when = day(of: item) else { return false }
            let past = item.status == .done || (item.kind == .plan && item.status == .open && when < now)
            return past && when >= since && when <= now
        }
    }

    /// The day it happened: a plan's start, else when I finished it.
    static func day(of item: Item) -> Date? {
        item.kind == .plan ? (item.startAt ?? item.completedAt) : (item.completedAt ?? item.startAt)
    }

    // MARK: - "After dinner, drinks"

    static func thenUsually(_ items: [Item], memories: [Memory], now: Date, calendar: Calendar) -> [Patterns.Insight] {
        let plans = happened(items, now: now, calendar: calendar).filter { $0.kind == .plan }
        var firsts: [String: Int] = [:]                 // dinner → 5 nights
        var pairs: [String: [(Item, Item)]] = [:]       // "dinner|drinks" → those nights
        let byDay = Dictionary(grouping: plans) { calendar.startOfDay(for: $0.startAt ?? now) }
        for (_, sameDay) in byDay {
            let timed = sameDay.compactMap { item -> (Item, String, Int)? in
                guard let what = activity(item, calendar: calendar), let hour = hour(of: item, calendar: calendar)
                else { return nil }
                return (item, what, hour)
            }.sorted { $0.2 < $1.2 }
            var counted = Set<String>()
            for (index, first) in timed.enumerated() {
                if counted.insert(first.1).inserted { firsts[first.1, default: 0] += 1 }
                // What came next that night (something different, within 5 hours).
                guard let next = timed.dropFirst(index + 1).first(where: { $0.1 != first.1 && $0.2 > first.2 }),
                      next.2 - first.2 <= 5 else { continue }
                pairs["\(first.1)|\(next.1)", default: []].append((first.0, next.0))
            }
        }
        return pairs.compactMap { key, nights -> Patterns.Insight? in
            let parts = key.split(separator: "|").map(String.init)
            let total = firsts[parts[0]] ?? 0
            guard nights.count >= minTimes, Double(nights.count) >= Double(total) * 0.6 else { return nil }
            let with = sharedPerson(nights.map(\.0))
            let first = with.map { "\(parts[0]) with \($0)" } ?? parts[0]
            let then = doing(parts[1])
            let memory = "After \(first), usually \(then.they)"
            guard !knows(memory, memories) else { return nil }
            return Patterns.Insight(
                id: "then-\(key)-\(with ?? "")",
                kind: .learned(memory: memory, repeatItem: nil, every: nil),
                title: "After \(first), you usually \(then.you)",
                message: "\(nights.count) of the last \(total) times. Want wait. to remember that, "
                    + "so it can suggest a spot for after?",
                systemImage: "arrow.turn.down.right")
        }
        .sorted { $0.id < $1.id }
    }

    /// "go for drinks" / "goes for drinks", "see a movie" / "sees a movie"…
    static func doing(_ activity: String) -> (you: String, they: String) {
        switch activity {
        case "drinks", "a walk": return ("go for \(activity)", "goes for \(activity)")
        case "coffee", "dessert": return ("get \(activity)", "gets \(activity)")
        case "a movie": return ("see a movie", "sees a movie")
        case "the gym": return ("go to the gym", "goes to the gym")
        default: return ("have \(activity)", "has \(activity)")  // brunch, lunch, dinner
        }
    }

    /// Someone who was there most of those times ("Angel").
    static func sharedPerson(_ items: [Item]) -> String? {
        var counts: [String: Int] = [:]
        for item in items { for person in Set(item.people ?? []) { counts[person, default: 0] += 1 } }
        guard let top = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
              Double(top.value) >= Double(items.count) * 2 / 3 else { return nil }
        return top.key
    }

    // MARK: - "Brunch with Ana every 2 weeks"

    static func regulars(_ items: [Item], memories: [Memory], now: Date, calendar: Calendar) -> [Patterns.Insight] {
        let plans = happened(items, now: now, calendar: calendar).filter { $0.kind == .plan }
        let byTitle = Dictionary(grouping: plans) { normalized($0.title) }
        return byTitle.compactMap { key, same -> Patterns.Insight? in
            let days = Set(same.compactMap { day(of: $0).map { calendar.startOfDay(for: $0) } }).sorted()
            guard days.count >= minTimes, let weeks = everyWeeks(days, calendar: calendar) else { return nil }
            let title = same.max { ($0.startAt ?? .distantPast) < ($1.startAt ?? .distantPast) }?.title ?? key
            let weekday = usualWeekday(days, calendar: calendar)
            let often = weeks == 1 ? "every week" : weeks == 4 ? "about once a month" : "about every \(weeks) weeks"
            let on = weekday.map { ", usually \($0)s" } ?? ""
            let memory = "\(title) \(often)\(on)"
            guard !knows(memory, memories) else { return nil }
            // The next one, if it's already on my schedule and doesn't repeat yet.
            let upcoming = items.first { item in
                item.deletedAt == nil && item.status == .open && item.repeatRule == nil
                    && normalized(item.title) == key && (item.startAt ?? .distantPast) > now
            }
            return Patterns.Insight(
                id: "regular-\(key)-\(weeks)",
                kind: .learned(memory: memory, repeatItem: upcoming, every: weeks),
                title: "\(title) happens \(often)",
                message: upcoming != nil
                    ? "It's come up \(days.count) times. Make the next one repeat, so it's always on the calendar?"
                    : "It's come up \(days.count) times. Want wait. to remember that?",
                systemImage: "arrow.clockwise")
        }
        .sorted { $0.id < $1.id }
    }

    /// 1, 2 or 4 when the gaps between times are steady (within a few days), else nil.
    static func everyWeeks(_ days: [Date], calendar: Calendar) -> Int? {
        let gaps = zip(days, days.dropFirst()).compactMap {
            calendar.dateComponents([.day], from: $0, to: $1).day
        }
        guard gaps.count >= minTimes - 1 else { return nil }
        let median = gaps.sorted()[gaps.count / 2]
        for weeks in [1, 2, 4] {
            let target = weeks * 7
            let slack = weeks == 4 ? 4 : weeks
            if abs(median - target) <= slack, gaps.allSatisfy({ abs($0 - target) <= slack * 2 }) { return weeks }
        }
        return nil
    }

    // MARK: - "Groceries on Sundays"

    static func usualDays(_ items: [Item], memories: [Memory], now: Date, calendar: Calendar) -> [Patterns.Insight] {
        let done = happened(items, now: now, calendar: calendar)
        let byTitle = Dictionary(grouping: done) { normalized($0.title) }
        return byTitle.compactMap { key, same -> Patterns.Insight? in
            let days = Set(same.compactMap { day(of: $0).map { calendar.startOfDay(for: $0) } }).sorted()
            let isPlan = same.allSatisfy { $0.kind == .plan }
            guard days.count >= minTimes, let weekday = usualWeekday(days, calendar: calendar, share: 0.75),
                  !(isPlan && everyWeeks(days, calendar: calendar) != nil)  // a regular says it better
            else { return nil }
            let title = same.max { (day(of: $0) ?? .distantPast) < (day(of: $1) ?? .distantPast) }?.title ?? key
            let memory = "Usually does \(title.lowercased()) on \(weekday)s"
            guard !knows(memory, memories) else { return nil }
            return Patterns.Insight(
                id: "usualday-\(key)-\(weekday)",
                kind: .learned(memory: memory, repeatItem: nil, every: nil),
                title: "\(title): usually \(weekday)s",
                message: "\(days.count) times lately, almost always on a \(weekday). "
                    + "Want wait. to remember, so it plans it there?",
                systemImage: "calendar")
        }
        .sorted { $0.id < $1.id }
    }

    /// The weekday most of these fell on (at least `share` of them), else nil.
    static func usualWeekday(_ days: [Date], calendar: Calendar, share: Double = 0.6) -> String? {
        var counts: [Int: Int] = [:]
        for day in days { counts[calendar.component(.weekday, from: day), default: 0] += 1 }
        guard let top = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
              Double(top.value) >= Double(days.count) * share else { return nil }
        return calendar.weekdaySymbols[top.key - 1]
    }

    // MARK: - Helpers

    /// "Brunch with Ána!" → "brunch with ana"
    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let spaced = String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " })
        return spaced.split(separator: " ").joined(separator: " ")
    }

    /// Already a memory (same words, any order of case and accents).
    static func knows(_ memory: String, _ memories: [Memory]) -> Bool {
        let wanted = normalized(memory)
        return memories.contains { normalized($0.text) == wanted }
    }
}
