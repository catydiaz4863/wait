import SwiftUI

/// 56 (Option A): when the app names itself in a sentence it's always the same mark:
/// **wait.** in bold and the theme's color, so "tell wait. in the chat" never reads
/// like the plain word. Markdown (**bold**) in the rest still works.
extension Text {
    init(brand sentence: String) {
        self = Self.branded(sentence, mark: Text("wait.").fontWeight(.heavy).foregroundStyle(Theme.primary))
    }

    /// The pieces between the marks, for tests: "tell wait. in" → ["tell ", " in"].
    static func brandParts(_ sentence: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var rest = Substring(sentence)
        while let range = rest.range(of: "wait.") {
            let before = rest[rest.startIndex..<range.lowerBound]
            current += before
            // Only the name: not a word that just ends in "wait." ("await.").
            if let last = (current.last ?? before.last), last.isLetter {
                current += "wait."
            } else {
                parts.append(current)
                current = ""
            }
            rest = rest[range.upperBound...]
        }
        parts.append(current + rest)
        return parts
    }

    private static func branded(_ sentence: String, mark: Text) -> Text {
        let parts = brandParts(sentence)
        var text = plain(parts[0])
        for part in parts.dropFirst() {
            text = text + mark + plain(part)
        }
        return text
    }

    private static func plain(_ part: String) -> Text {
        if let rich = try? AttributedString(markdown: part, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(rich)
        }
        return Text(verbatim: part)
    }
}
