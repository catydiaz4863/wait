import Foundation

/// Turns what I typed into a clean title: "i gotta wash the dishes in an hour from now"
/// → "Wash the dishes". The time itself is kept in the When chips, so it's taken out
/// of the title. Simple rules only; AI rewording comes in M4.
enum TitleCleanup {
    /// - Parameter removingTime: take time words out (only when the When chips
    ///   came from the same words, so nothing is lost).
    static func clean(_ text: String, removingTime: Bool) -> String {
        let original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var title = original

        if removingTime {
            for pattern in timePatterns {
                title = remove(pattern, from: title)
            }
            title = removeDetectedDates(from: title)
        }

        var previous = ""
        while previous != title {
            previous = title
            title = title.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ",.;:-–—")))
            title = remove(leadingFiller, from: title)
            title = remove(trailingDangling, from: title)
        }
        title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        title = title.replacingOccurrences(of: #"\s+([,.!?])"#, with: "$1", options: .regularExpression)

        guard !title.isEmpty else { return capitalizedFirst(original) }
        return capitalizedFirst(title)
    }

    // MARK: - Rules

    private static let timePatterns: [NSRegularExpression] = [
        // Same patterns QuickGuess reads times with, case-insensitive here.
        caseInsensitive(QuickGuess.relativePattern),
        caseInsensitive(QuickGuess.clockPattern),
        regex(#"\b(?:from\s+now|desde\s+ahora)\b"#),
        regex(#"\b(?:pasado\s+)?(?<!la\s)(?:mañana|manana)\b"#),
        regex(#"\b(?:today|tonight|tomorrow|tmrw|tmr|hoy|esta\s+noche)\b"#),
        regex(#"\b(?:this|next)?\s*(?:weekend|finde)\b"#),
        regex(#"\b(?:this|in\s+the|por\s+la|en\s+la|de\s+la)\s+(?:morning|afternoon|evening|night|mañana|manana|tarde|noche)\b"#),
    ]

    /// "i gotta", "remind me to", "tengo que"… at the start.
    private static let leadingFiller = regex(#"""
        ^(?:
            (?:(?:i|we)\s+)?(?:gotta|got\s+to|have\s+to|need\s+to|needa|should|wanna|want\s+to|must)
          | remind\s+me\s+to | remember\s+to | don'?t\s+forget\s+to | dont\s+forget\s+to
          | also | and | pls | please | ugh | ok | okay | so
          | tengo\s+que | hay\s+que | necesito | recu[eé]rdame(?:\s+de)? | acu[eé]rdate\s+de | tengo
        )(?:\s+|,\s*)
        """#, extended: true)

    /// "…on", "…at", "…y" left hanging after a time was taken out.
    private static let trailingDangling = regex(#"\s+(?:on|at|by|for|and|y|para|el|la|en)$"#)

    // MARK: - Helpers

    private static func removeDetectedDates(from text: String) -> String {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else {
            return text
        }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var result = text
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: " ")
        }
        return result
    }

    private static func remove(_ pattern: NSRegularExpression, from text: String) -> String {
        pattern.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    private static func capitalizedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    private static func regex(_ pattern: String, extended: Bool = false) -> NSRegularExpression {
        var options: NSRegularExpression.Options = [.caseInsensitive]
        if extended { options.insert(.allowCommentsAndWhitespace) }
        return try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static func caseInsensitive(_ pattern: NSRegularExpression) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern.pattern, options: pattern.options.union(.caseInsensitive))
    }
}
