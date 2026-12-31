import Foundation

/// Private things never go to the AI, so the chat can't see them (C9). When I ask the chat
/// about something that matches one of my private things by name, a small line says why
/// it isn't in the answer, instead of the chat acting like it doesn't exist. Checked on
/// the phone only: the private thing itself is never sent. Pure, unit-tested.
enum PrivateMention {
    /// "🔒 “Therapy” is private, so the chat can't see it…", or nil.
    static func note(_ text: String, items: [Item]) -> String? {
        let said = Set(words(text))
        guard !said.isEmpty else { return nil }
        let hit = items.first { item in
            guard item.deletedAt == nil, item.keepPrivate == true else { return false }
            let named = words(item.title).filter { $0.count >= 4 }
            return !named.isEmpty && named.contains(where: said.contains)
        }
        guard let hit else { return nil }
        return "🔒 “\(hit.title)” is private (kept on your phone, away from the AI), so the chat can't see it. "
            + "That's why it isn't in this answer. It's on Home and your calendar as usual."
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}
