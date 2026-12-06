import Foundation

/// "Get your shit together": when everything feels like too much, wait. picks
/// up to 3 things to do now and the rest can wait. It guesses my time (until the
/// next plan) so there's nothing to fill in; I can say "15 min" or "low energy".
/// Pure logic, on the phone, no AI. Unit-tested.
enum PickThree {
    enum Energy: String, CaseIterable, Identifiable {
        case okay, low

        var id: String { rawValue }
        var label: String { self == .okay ? "I'm okay" : "Low energy" }
    }

    enum Time: Hashable, Identifiable {
        /// Until my next plan (or the end of my day).
        case auto
        case minutes(Int)

        var id: String {
            switch self {
            case .auto: return "auto"
            case .minutes(let minutes): return "\(minutes)"
            }
        }

        static let choices: [Time] = [.auto, .minutes(15), .minutes(30), .minutes(60), .minutes(180)]
    }

    /// One thing to do, and why it made the cut.
    struct Pick: Identifiable, Equatable {
        let item: Item
        let minutes: Int
        let reason: String
        var id: String { item.id }

        /// The reason as a sentence, so it's clear why this one: "It's due today."
        var why: String { PickThree.why(reason) }
    }

    static func why(_ reason: String) -> String {
        switch reason {
        case "Overdue": return "It's overdue. Getting it off your plate will feel good."
        case "Due today": return "It's due today."
        case "Has to happen": return "You marked it as has to happen."
        case "Money": return "Money things get more stressful the longer they wait."
        case "Quick win": return "It's quick, an easy way to get going."
        case "Been waiting a while": return "It's been on your list for a while."
        case "Coming up": return "It's coming up soon. Doing it now means one less thing later."
        default: return "It fits the time you have."
        }
    }

    /// How much time I have right now: until my next plan (minus 15 minutes to get
    /// ready) or the end of my day, at most 3 hours. Late at night: 30 minutes.
    struct Window: Equatable {
        let minutes: Int
        /// The plan that ends it, if any.
        let before: Item?
    }

    static let maxWindow = 180
    static let readyBuffer = 15

    static func window(items: [Item], now: Date, hours: Slotting.Window, calendar: Calendar) -> Window {
        let dayStart = calendar.startOfDay(for: now)
        let endOfMyDay = dayStart.addingTimeInterval(TimeInterval(hours.end * 60))
        let next = items
            .filter { item in
                guard item.kind == .plan, item.timePrecision == .exact, item.deletedAt == nil,
                      item.status == .open || item.status == .waiting, let start = item.startAt else { return false }
                return start > now && calendar.isDate(start, inSameDayAs: now)
            }
            .min { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
        if let next, let start = next.startAt {
            let minutes = Int(start.timeIntervalSince(now) / 60) - readyBuffer
            return Window(minutes: min(max(minutes, 0), maxWindow), before: next)
        }
        let left = Int(endOfMyDay.timeIntervalSince(now) / 60)
        return Window(minutes: left > 0 ? min(left, maxWindow) : 30, before: nil)
    }

    // MARK: Picking

    /// Things I could do right now: my own open to-dos (and money I owe) that are
    /// overdue, for today (any time: wait. often picked that time for me), undated,
    /// or coming up in the next week (doing those early is a bonus).
    /// Not plans (they happen at their time) and not things I'm waiting on.
    static func candidates(_ items: [Item], now: Date, calendar: Calendar) -> [Item] {
        let weekOut = calendar.date(byAdding: .day, value: upcomingDays + 1, to: calendar.startOfDay(for: now)) ?? now
        return items.filter { item in
            guard item.status == .open, item.deletedAt == nil,
                  item.kind == .task || item.kind == .money else { return false }
            guard let start = item.startAt, item.timePrecision != .none else { return true }
            return start < weekOut
        }
    }

    static let upcomingDays = 7

    /// Up to 3 picks that fit the time, most important first, then the quickest one
    /// moved to the front so there's an easy start.
    static func picks(_ items: [Item], time: Time, energy: Energy, skipping: Set<String> = [],
                      now: Date, hours: Slotting.Window, calendar: Calendar) -> [Pick] {
        let available: Int
        switch time {
        case .auto: available = window(items: items, now: now, hours: hours, calendar: calendar).minutes
        case .minutes(let minutes): available = minutes
        }
        let budget = max(available, 10)
        let ranked = candidates(items, now: now, calendar: calendar)
            .filter { !skipping.contains($0.id) }
            .compactMap { item -> (Pick, Int)? in
                let minutes = estimate(item)
                if minutes > budget { return nil }
                if energy == .low && minutes > 30 { return nil }
                let (score, reason) = score(item, minutes: minutes, energy: energy, now: now, calendar: calendar)
                return (Pick(item: item, minutes: minutes, reason: reason), score)
            }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                return a.0.item.createdAt < b.0.item.createdAt
            }

        // Fill the time: skip a pick that would overrun what's left, keep looking.
        var chosen: [Pick] = []
        var used = 0
        for (pick, _) in ranked where chosen.count < 3 {
            guard chosen.isEmpty || used + pick.minutes <= budget else { continue }
            chosen.append(pick)
            used += pick.minutes
        }
        // Start with an easy win.
        if let quickest = chosen.indices.min(by: { chosen[$0].minutes < chosen[$1].minutes }), quickest != 0,
           chosen[quickest].minutes < chosen[0].minutes {
            chosen.insert(chosen.remove(at: quickest), at: 0)
        }
        return chosen
    }

    /// Higher is more worth doing now. The reason is the strongest one.
    static func score(_ item: Item, minutes: Int, energy: Energy, now: Date, calendar: Calendar) -> (Int, String) {
        let today = calendar.startOfDay(for: now)
        var score = 0
        var reasons: [(Int, String)] = []

        if let span = item.daySpan(in: calendar) {
            if span.last < today {
                let days = calendar.dateComponents([.day], from: span.last, to: today).day ?? 1
                score += 40 + min(days, 5) * 2
                reasons.append((90, "Overdue"))
            } else if span.first <= today {
                score += 30
                reasons.append((80, "Due today"))
            } else {
                // Later this week: only when there's room, sooner first.
                let days = calendar.dateComponents([.day], from: today, to: span.first).day ?? 7
                score += max(8 - days, 0)
                reasons.append((50, "Coming up"))
            }
        }
        if item.importance == .must {
            score += 50
            reasons.append((70, "Has to happen"))
        }
        if item.kind == .money {
            score += 10
            reasons.append((60, "Money"))
        }
        if minutes <= 10 {
            score += energy == .low ? 30 : 8
            reasons.append((energy == .low ? 85 : 40, "Quick win"))
        } else if energy == .low && minutes <= 30 {
            score += 10
        }
        let days = calendar.dateComponents([.day], from: item.createdAt, to: now).day ?? 0
        if days >= 14 {
            score += min(days / 7, 4) * 3
            reasons.append((30, "Been waiting a while"))
        }
        let reason = reasons.max { $0.0 < $1.0 }?.1 ?? "Fits your time"
        return (score, reason)
    }

    // MARK: How long things take

    private static let quickWords = [
        "call", "text", "email", "e-mail", "reply", "respond", "pay", "venmo", "zelle", "book", "schedule",
        "order", "cancel", "renew", "sign", "send", "message", "confirm", "rsvp", "llamar", "mandar", "pagar",
    ]
    private static let longWords = [
        "clean", "laundry", "groceries", "grocery", "shopping", "errands", "organize", "declutter", "taxes",
        "study", "homework", "workout", "gym", "cook", "meal prep", "paperwork", "pack", "limpiar", "lavar",
    ]

    /// A rough guess from the words: quick messages and payments ~10 min, chores and
    /// errands ~60, everything else ~30.
    static func estimate(_ item: Item) -> Int {
        let words = item.title.lowercased()
        func has(_ list: [String]) -> Bool {
            list.contains { word in
                words.range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))\\b", options: .regularExpression) != nil
            }
        }
        if has(longWords) { return 60 }
        if has(quickWords) || item.kind == .money { return 10 }
        return 30
    }

    /// "~10 min", "~1 h".
    static func label(minutes: Int) -> String {
        minutes >= 60 ? "~\(minutes / 60) h" : "~\(minutes) min"
    }

    /// "About 1 h 40 min before Dentist." / "About 2 h left in your day."
    static func describe(_ window: Window) -> String {
        let hours = window.minutes / 60, rest = window.minutes % 60
        let amount = hours == 0 ? "\(rest) min" : rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
        if let plan = window.before { return "About \(amount) before \(plan.title)." }
        return "About \(amount) to work with."
    }
}
