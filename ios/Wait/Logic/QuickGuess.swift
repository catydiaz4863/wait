import Foundation

/// Simple, deterministic guesses from what I type, so the editor's chips are
/// pre-filled and I only correct what's wrong. English only for now;
/// AI understanding (incl. Spanish) replaces most of this in M4.
struct QuickGuess: Equatable {
    var when: WhenSelection?
    var kind: Item.Kind?
    var importance: Item.Importance?
    var firmness: Item.Firmness?

    static func guess(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> QuickGuess {
        let lower = text.lowercased()
        guard !lower.trimmingCharacters(in: .whitespaces).isEmpty else { return QuickGuess() }

        return QuickGuess(
            when: guessWhen(lower, now: now, calendar: calendar),
            kind: guessKind(lower),
            importance: guessImportance(lower),
            firmness: guessFirmness(lower))
    }

    // MARK: - When

    static func guessWhen(_ lower: String, now: Date, calendar: Calendar) -> WhenSelection? {
        if has(lower, "tonight") { return WhenSelection(kind: .tonight) }
        if has(lower, "weekend") { return WhenSelection(kind: .weekend) }

        let part = PartOfDay.allCases.first { has(lower, $0.rawValue) }

        if let found = detectDate(in: lower) {
            let day = calendar.startOfDay(for: found.date)
            let today = calendar.startOfDay(for: now)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today

            if found.hasTime {
                return WhenSelection(kind: .custom, date: found.date, mode: .exact)
            }
            if let part {
                if day == today && part == .evening { return WhenSelection(kind: .tonight) }
                return WhenSelection(kind: .custom, date: day, mode: .part(part))
            }
            if day == today { return WhenSelection(kind: .today) }
            if day == tomorrow { return WhenSelection(kind: .tomorrow) }
            return WhenSelection(kind: .custom, date: day, mode: .allDay)
        }

        if has(lower, "today") { return WhenSelection(kind: .today) }
        if has(lower, "tomorrow") || has(lower, "tmrw") || has(lower, "tmr") {
            return WhenSelection(kind: .tomorrow)
        }
        return nil
    }

    /// Uses Apple's built-in date detection ("Friday 6pm", "Dec 12", "next Saturday").
    private static func detectDate(in text: String) -> (date: Date, hasTime: Bool)? {
        guard
            let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
            let match = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let date = match.date
        else { return nil }

        // Without a time, the detector defaults to 12:00. Treat that as "no time"
        // unless I actually wrote noon or 12.
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let looksLikeDefaultNoon = components.hour == 12 && components.minute == 0
            && !text.contains("12") && !text.contains("noon")
        return (date, !looksLikeDefaultNoon)
    }

    // MARK: - Kind, importance, firmness

    static func guessKind(_ lower: String) -> Item.Kind? {
        if lower.contains("$") || hasAny(lower, ["owe", "owes", "pay back", "paid back", "venmo", "zelle", "lend", "lent", "borrow", "borrowed"]) {
            return .money
        }
        if hasAny(lower, ["waiting on", "waiting for", "wait for", "hear back", "follow up", "get back to me"]) {
            return .loop
        }
        if hasAny(lower, ["brunch", "lunch", "dinner", "drinks", "party", "concert", "trip", "flight", "date",
                          "hang", "hangout", "hang out", "movie", "movies", "wedding", "birthday", "appointment",
                          "appt", "doctor", "dentist", "meet", "photoshoot"]) {
            return .plan
        }
        return nil
    }

    static func guessImportance(_ lower: String) -> Item.Importance? {
        if hasAny(lower, ["maybe", "someday", "should probably", "might", "eventually"]) {
            return .nice
        }
        if lower.contains("$") || hasAny(lower, ["rent", "bill", "bills", "pay", "due", "deadline", "owe", "appointment", "appt",
                          "doctor", "dentist", "flight", "taxes", "renew", "submit", "urgent", "asap", "must"]) {
            return .must
        }
        return nil
    }

    static func guessFirmness(_ lower: String) -> Item.Firmness? {
        if hasAny(lower, ["maybe", "might", "possibly", "tentative", "tbd", "we'll see", "prob"]) {
            return .tentative
        }
        if hasAny(lower, ["flight", "trip", "concert", "wedding", "tickets", "ticket", "funeral", "graduation"]) {
            return .locked
        }
        return nil
    }

    // MARK: - Matching

    /// Whole-word (or whole-phrase) match, so "pay" doesn't match "paycheck"… mostly.
    static func has(_ text: String, _ word: String) -> Bool {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    static func hasAny(_ text: String, _ words: [String]) -> Bool {
        words.contains { has(text, $0) }
    }
}
