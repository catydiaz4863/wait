import Foundation

/// With AI chat off, the New form opens with what I typed (C8). This finds the parts the
/// phone can't work out by itself, so the form can say so instead of quietly ignoring
/// them: repeats ("every other Tuesday"), exceptions ("except holidays"), conditions
/// ("unless it rains") and people to remind. English and Spanish. Pure, unit-tested.
enum NoAIHints {
    /// Words that start something the phone can't read, through the end of that phrase.
    private static let starts = [
        "every other", "every", "each", "except", "unless", "until", "only if", "if it", "biweekly", "fortnightly",
        "twice a", "three times", "remind ", "tell ",
        "cada", "todos los", "todas las", "excepto", "menos los", "salvo", "a menos que", "hasta que", "si llueve",
        "recuérdale", "recuerdale", "dile a",
    ]
    /// Where a phrase ends.
    private static let stops: Set<Character> = [",", ".", ";", "!", "?", "\n", "(", ")"]

    /// "every other Tuesday except holidays" → ["every other Tuesday", "except holidays"].
    static func unread(_ text: String) -> [String] {
        let lower = text  // searched case-insensitively, so indices stay the text's own
        // Where each starting phrase is. Longer ones are listed first and win ("every other" over "every").
        var hits: [Range<String.Index>] = []
        for start in starts {
            var from = lower.startIndex
            while from < lower.endIndex, let hit = lower.range(of: start, options: [.caseInsensitive, .diacriticInsensitive], range: from..<lower.endIndex) {
                from = hit.upperBound
                // A whole word: not "everyone" for "every", not "beach" for "each".
                let before = hit.lowerBound == lower.startIndex ? " " : lower[lower.index(before: hit.lowerBound)]
                let after = hit.upperBound == lower.endIndex ? " " : lower[hit.upperBound]
                guard !before.isLetter, start.hasSuffix(" ") || !after.isLetter else { continue }
                if hits.contains(where: { $0.overlaps(hit) }) { continue }
                hits.append(hit)
            }
        }
        // Each runs to the end of its phrase, or to where the next one starts.
        let sorted = hits.sorted { $0.lowerBound < $1.lowerBound }
        var phrases: [String] = []
        for (index, hit) in sorted.enumerated() {
            let next = index + 1 < sorted.count ? sorted[index + 1].lowerBound : lower.endIndex
            var end = hit.upperBound
            while end < next, !stops.contains(lower[end]) { end = lower.index(after: end) }
            let phrase = String(text[hit.lowerBound..<end]).trimmingCharacters(in: .whitespaces)
            if !phrase.isEmpty, !phrases.contains(phrase) { phrases.append(phrase) }
        }
        return Array(phrases.prefix(3))
    }

    /// "Without the AI, wait. couldn't work out “every other Tuesday” or “except holidays”. Set it below."
    static func sentence(_ phrases: [String]) -> String? {
        guard !phrases.isEmpty else { return nil }
        let quoted = phrases.map { "“\($0)”" }
        let list = quoted.count == 1 ? quoted[0] : quoted.dropLast().joined(separator: ", ") + " or " + quoted.last!
        return "Without the AI, wait. couldn't work out \(list). Set it below."
    }
}
