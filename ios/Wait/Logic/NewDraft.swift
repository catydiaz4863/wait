import Foundation

/// The New form I didn't finish (A1): a call came in, I swiped it closed, or the app was
/// closed. What I'd typed is kept on this phone, and the next time I open New it asks
/// "You were still working on this. Finish it?". Saving or Cancel clears it; it's
/// forgotten after a day.
struct NewDraft: Codable, Equatable {
    var title: String
    var note: String
    var savedAt: Date

    static let key = "editorNewDraft"
    static let keepFor: TimeInterval = 24 * 3600

    /// Keeps what's typed so far (nothing when the title is empty).
    static func keep(title: String, note: String, now: Date = Date(), _ defaults: UserDefaults = .standard) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            clear(defaults)
            return
        }
        let draft = NewDraft(title: title, note: note.trimmingCharacters(in: .whitespacesAndNewlines), savedAt: now)
        defaults.set(try? JSONEncoder().encode(draft), forKey: key)
    }

    /// The unfinished one, if it's from the last day.
    static func recent(now: Date = Date(), _ defaults: UserDefaults = .standard) -> NewDraft? {
        guard let data = defaults.data(forKey: key),
              let draft = try? JSONDecoder().decode(NewDraft.self, from: data) else { return nil }
        guard now.timeIntervalSince(draft.savedAt) < keepFor else {
            clear(defaults)
            return nil
        }
        return draft
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
