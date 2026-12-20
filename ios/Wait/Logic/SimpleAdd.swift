import Foundation

/// 46: with AI chat off (or a private message), easy sentences are added on the phone
/// right away, with Undo: "dentist tomorrow at 3pm", "call mom friday",
/// "remind me to take out the trash tonight". Anything harder returns nil, so the form
/// opens with what could be told filled in. Nothing leaves the phone.
enum SimpleAdd {
    /// What to add, or nil when the form should open instead.
    static func item(from text: String, now: Date = Date(), calendar: Calendar = .current) -> Item? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSimple(trimmed) else { return nil }
        let guess = QuickGuess.guess(trimmed, now: now, calendar: calendar)
        // Needs a day or a time; money and "waiting on" have more to them.
        guard let when = guess.when, when.kind != .none, when.kind != .weekend else { return nil }
        guard guess.kind == nil || guess.kind == .plan else { return nil }

        let title = TitleCleanup.clean(trimmed, removingTime: true)
        // Nothing left once the time is out ("tomorrow at 3"): cleanup hands back the words as typed.
        guard title.count >= 2, title.lowercased() != trimmed.lowercased() else { return nil }

        var item = Item(title: title)
        let exact: Bool = {
            guard when.kind == .custom, case .exact = when.mode else { return false }
            return true
        }()
        let remind = trimmed.lowercased().hasPrefix("remind me")
        // A time makes it a plan ("dentist tomorrow at 3pm"); "remind me…" stays a to-do.
        item.kind = remind ? .task : (exact || guess.kind == .plan ? .plan : .task)
        item.importance = guess.importance ?? .nice
        item.firmness = item.kind == .plan ? (guess.firmness ?? .flexible) : .flexible
        when.apply(to: &item, now: now, calendar: calendar)
        return item
    }

    /// One short thing: no question, no list of things, nothing vague or repeating.
    static func isSimple(_ text: String) -> Bool {
        let lower = " " + text.lowercased() + " "
        guard !text.isEmpty, !text.contains("?"), !text.contains("\n") else { return false }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count <= 12 else { return false }
        let hard = [" and ", " or ", " then ", " also ", ", ", " every ", " each ", " daily ", " weekly ",
                    " monthly ", " sometime", " maybe ", " might ", " someday", " between ", " until ",
                    " before ", " after ", " next week", " this week", " next month", " cancel", " move ",
                    " delete ", " change ", " done ", " finished ", " cada ", " todos los "]
        return !hard.contains { lower.contains($0) }
    }

    /// With a list open: "eggs, milk and bread" → three entries. Nil when it isn't list-like.
    static func listEntries(from text: String) -> [String]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("?"), trimmed.count <= 200 else { return nil }
        let parts = trimmed
            .replacingOccurrences(of: #"\s+(?:and|y|&)\s+"#, with: ",", options: [.regularExpression, .caseInsensitive])
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty, parts.allSatisfy({ $0.split(separator: " ").count <= 5 }) else { return nil }
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }
}
