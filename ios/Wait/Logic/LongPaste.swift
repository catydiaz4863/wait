import Foundation

/// A message longer than the chat takes, cut into parts that each fit (C5): at a blank
/// line if there's one in reach, else at the end of a sentence or line, else at a space.
/// Nothing is dropped. Pure, unit-tested.
enum LongPaste {
    /// At most this many parts: past that it's a document, not a message.
    static let maxParts = 5

    static func parts(_ text: String, limit: Int) -> [String] {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard limit > 100 else { return [String(rest)] }
        var parts: [String] = []
        while rest.count > limit {
            let window = rest.prefix(limit)
            // Don't cut in the first half: parts stay a fair size.
            let floor = window.index(window.startIndex, offsetBy: limit / 2)
            let cut = lastBreak(in: window, after: floor, ["\n\n"])
                ?? lastBreak(in: window, after: floor, [". ", "! ", "? ", "\n"])
                ?? lastBreak(in: window, after: floor, [" "])
                ?? window.endIndex
            parts.append(String(rest[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines))
            rest = rest[cut...].drop { $0.isWhitespace }
        }
        if !rest.isEmpty { parts.append(String(rest)) }
        return parts.filter { !$0.isEmpty }
    }

    /// Fits in `maxParts` parts of `limit`.
    static func fits(_ text: String, limit: Int) -> Bool {
        parts(text, limit: limit).count <= maxParts
    }

    /// Just after the last of these breaks in the window, if it's past `floor`.
    private static func lastBreak(in window: Substring, after floor: Substring.Index, _ marks: [String]) -> Substring.Index? {
        marks.compactMap { window.range(of: $0, options: .backwards)?.upperBound }
            .filter { $0 > floor }
            .max()
    }
}
