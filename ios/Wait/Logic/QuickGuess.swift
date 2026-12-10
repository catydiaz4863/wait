import Foundation

/// Simple, deterministic guesses from what I type, so the editor's chips are
/// pre-filled and I only correct what's wrong. Mostly English, plus common
/// Spanish times; AI understanding replaces most of this in M4.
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
        // 1. "in an hour", "in 20 min", "en media hora": an exact moment from now.
        if let moment = relativeTime(lower, now: now, calendar: calendar) {
            return WhenSelection(kind: .custom, date: moment, mode: .exact)
        }

        // Read the clock time first, then look for a day in what's left,
        // so "at 9" alone never gets turned into a day by Apple's detector.
        let clock = clockTime(lower)
        var dayText = lower
        if let clock { dayText.replaceSubrange(clock.range, with: " ") }
        let detected = detectDate(in: dayText)
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let tonight = has(lower, "tonight") || has(lower, "esta noche")

        // The day, if I named one ("tomorrow", "mañana", "Friday", "Dec 12").
        var namedDay: Date?
        if has(lower, "pasado mañana") || has(lower, "pasado manana") {
            namedDay = calendar.date(byAdding: .day, value: 2, to: today)
        } else if has(lower, "tomorrow") || has(lower, "tmrw") || has(lower, "tmr") || saysMañana(lower) {
            namedDay = tomorrow
        } else if has(lower, "today") || has(lower, "hoy") || tonight {
            namedDay = today
        } else if let detected {
            namedDay = calendar.startOfDay(for: detected.date)
        }

        // 2. "at 3", "a las 8 de la noche", "tomorrow at 9:30": an exact time.
        if let clock {
            let day = namedDay ?? today
            var hour = clock.hour
            if clock.pm == true, hour < 12 { hour += 12 }
            if clock.pm == false, hour == 12 { hour = 0 }
            if clock.pm == nil {
                if tonight, hour < 12 { hour += 12 }
                else if (1...6).contains(hour) { hour += 12 }  // "at 3" means the afternoon
            }
            guard var moment = calendar.date(bySettingHour: hour, minute: clock.minute, second: 0, of: day) else {
                return nil
            }
            if namedDay == nil, moment <= now {
                // "at 9" when it's 10am: tonight at 9 if that works, else tomorrow.
                if clock.pm == nil, hour < 12,
                   let later = calendar.date(byAdding: .hour, value: 12, to: moment), later > now {
                    moment = later
                } else {
                    moment = calendar.date(byAdding: .day, value: 1, to: moment) ?? moment
                }
            }
            return WhenSelection(kind: .custom, date: moment, mode: .exact)
        }

        if let detected, detected.hasTime {
            return WhenSelection(kind: .custom, date: detected.date, mode: .exact)
        }

        // 3. Just a day, maybe with a rough part of it.
        if tonight { return WhenSelection(kind: .tonight) }
        if has(lower, "weekend") || has(lower, "finde") { return WhenSelection(kind: .weekend) }

        let part = PartOfDay.allCases.first { has(lower, $0.rawValue) }
        guard let day = namedDay else { return nil }
        if let part {
            if day == today && part == .evening { return WhenSelection(kind: .tonight) }
            return WhenSelection(kind: .custom, date: day, mode: .part(part))
        }
        if day == today { return WhenSelection(kind: .today) }
        if day == tomorrow { return WhenSelection(kind: .tomorrow) }
        return WhenSelection(kind: .custom, date: day, mode: .allDay)
    }

    // MARK: Relative times

    static let relativePattern = try! NSRegularExpression(pattern: #"""
        \b(?:in|en)\s+
        (?:(\d+(?:\.\d+)?)\s*|(an?|one|un|una|half\ an?|media|a\ couple\ of|a\ couple|couple\ of|couple|a\ few|
        two|three|four|five|ten|fifteen|twenty|thirty|forty[-\ ]five|dos|tres|cuatro|cinco|diez|quince|veinte|treinta)\s+)
        (hours?|hrs?|h|minutes?|mins?|m|horas?|minutos?)(?!\w)
        (\s+and\s+a\s+half|\s+y\s+media)?
        """#, options: [.allowCommentsAndWhitespace])

    private static let wordAmounts: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "un": 1, "una": 1,
        "half a": 0.5, "half an": 0.5, "media": 0.5,
        "a couple of": 2, "a couple": 2, "couple of": 2, "couple": 2, "a few": 3,
        "two": 2, "three": 3, "four": 4, "five": 5, "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30,
        "forty-five": 45, "forty five": 45,
        "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "diez": 10, "quince": 15, "veinte": 20, "treinta": 30,
    ]

    /// "in an hour", "in 20 min", "in half an hour", "in an hour and a half",
    /// "en una hora", "en 20 minutos", "en media hora". Rounded to the minute.
    static func relativeTime(_ lower: String, now: Date, calendar: Calendar) -> Date? {
        let range = NSRange(lower.startIndex..., in: lower)
        guard let match = relativePattern.firstMatch(in: lower, range: range) else { return nil }
        func group(_ index: Int) -> String? {
            Range(match.range(at: index), in: lower).map { String(lower[$0]) }
        }

        guard let amount = group(1).flatMap(Double.init) ?? group(2).flatMap({ wordAmounts[$0] }),
              let unit = group(3) else { return nil }
        let unitMinutes: Double = unit.hasPrefix("h") ? 60 : 1
        let extra: Double = group(4) == nil ? 0 : 0.5
        let minutes = ((amount + extra) * unitMinutes).rounded()
        guard minutes > 0, minutes <= 24 * 60 else { return nil }

        let target = now.addingTimeInterval(minutes * 60)
        let seconds = calendar.component(.second, from: target)
        return calendar.date(byAdding: .second, value: -seconds, to: target)
    }

    // MARK: Clock times

    static let clockPattern = try! NSRegularExpression(pattern: #"""
        (?:\bat\s+|\ba\s+las?\s+|@\s*)
        (\d{1,2})(?::(\d{2}))?(?:\s+y\s+(media|cuarto))?
        (?:\s*(am|pm|a\.m\.|p\.m\.|de\ la\ mañana|de\ la\ manana|de\ la\ tarde|de\ la\ noche))?
        (?!\w)
        """#, options: [.allowCommentsAndWhitespace])

    /// "at 3", "at 9:30pm", "@ 7", "a las 3", "a la 1 y media", "a las 8 de la noche".
    /// `pm` is nil when I didn't say morning or evening.
    static func clockTime(_ lower: String) -> (hour: Int, minute: Int, pm: Bool?, range: Range<String.Index>)? {
        let range = NSRange(lower.startIndex..., in: lower)
        guard let match = clockPattern.firstMatch(in: lower, range: range),
              let matched = Range(match.range, in: lower) else { return nil }
        func group(_ index: Int) -> String? {
            Range(match.range(at: index), in: lower).map { String(lower[$0]) }
        }

        guard let hour = group(1).flatMap(Int.init), hour <= 23 else { return nil }
        var minute = group(2).flatMap(Int.init) ?? 0
        switch group(3) {
        case "media": minute = 30
        case "cuarto": minute = 15
        default: break
        }
        guard minute < 60 else { return nil }

        let pm: Bool?
        switch group(4) {
        case "pm", "p.m.", "de la tarde", "de la noche": pm = true
        case "am", "a.m.", "de la mañana", "de la manana": pm = false
        default: pm = hour >= 13 ? true : nil
        }
        return (hour, minute, pm, matched)
    }

    /// "mañana" means tomorrow, unless it's "de la mañana" / "por la mañana" (the morning).
    static func saysMañana(_ lower: String) -> Bool {
        lower.range(of: #"(?<!la )\b(mañana|manana)\b"#, options: .regularExpression) != nil
    }

    /// Uses Apple's built-in date detection ("Friday 6pm", "Dec 12", "next Saturday").
    private static func detectDate(in text: String) -> (date: Date, hasTime: Bool)? {
        guard
            let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
            let match = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let date = match.date
        else { return nil }

        // The detector invents times: 12:00 when there's none, and a set hour for
        // words like "tonight". Only trust a time I actually wrote ("7:30", "9pm", "noon").
        let wroteATime = text.contains(where: \.isNumber) || text.contains("noon") || text.contains("midnight")
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let looksLikeDefaultNoon = components.hour == 12 && components.minute == 0
            && !text.contains("12") && !text.contains("noon")
        return (date, wroteATime && !looksLikeDefaultNoon)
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
                          "doctor", "dentist", "flight", "taxes", "renew", "submit", "urgent", "asap", "must",
                          "remind me", "don't forget", "dont forget", "don't let me forget", "recuérdame", "recuerdame"]) {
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
