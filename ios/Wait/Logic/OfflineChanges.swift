import Foundation

/// L3: on a shared list the newest change wins, one thing at a time. When this phone was
/// offline and comes back, a line on the list says what the others changed meanwhile
/// ("While you were offline, Maya changed 3 things"). Nothing is merged or asked.
enum OfflineChanges {
    struct Note: Codable, Equatable {
        var count: Int
        /// Who changed them, when only one other person is on it. Otherwise nil ("People on it").
        var who: String?
        var at: Date
    }

    static let offlineKey = "offlineChanges.since"
    static let notesKey = "offlineChanges.notes"
    /// A note stays this long, unless the list is opened and closed first.
    static let keep: TimeInterval = 24 * 3600

    // MARK: Offline or not

    /// A sync failed, or the phone lost its connection: remember since when.
    static func markOffline(_ now: Date = Date(), _ defaults: UserDefaults = .standard) {
        if defaults.object(forKey: offlineKey) == nil { defaults.set(now, forKey: offlineKey) }
    }

    static func wasOffline(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: offlineKey) != nil
    }

    /// Back in step with everyone.
    static func markOnline(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: offlineKey)
    }

    // MARK: What changed

    /// The lists someone else changed, from rows that just came in: entries on lists I was
    /// already on, that aren't my own changes going up in the same sync.
    static func changed(rows: [SyncWire.RemoteShareRow], mine: Set<String>, shares: [Share]) -> [String: Note] {
        var counts: [String: Int] = [:]
        for row in rows where row.entry != nil && !mine.contains(row.id) {
            counts[row.groupId, default: 0] += 1
        }
        var notes: [String: Note] = [:]
        for (listId, count) in counts {
            guard let share = shares.first(where: { $0.id == listId }), share.kind == .list, share.isGoing else { continue }
            let going = share.others.filter(\.isGoing)
            notes[listId] = Note(count: count, who: going.count == 1 ? going[0].displayName : nil, at: Date())
        }
        return notes
    }

    /// "While you were offline, Maya changed 3 things."
    static func text(_ note: Note) -> String {
        let things = note.count == 1 ? "1 thing" : "\(note.count) things"
        return "While you were offline, \(note.who ?? "people on it") changed \(things). The newest change stays."
    }

    // MARK: Kept on this phone

    static func notes(_ defaults: UserDefaults = .standard) -> [String: Note] {
        guard let data = defaults.data(forKey: notesKey),
              let notes = try? JSONDecoder().decode([String: Note].self, from: data) else { return [:] }
        return notes
    }

    static func note(for listId: String, now: Date = Date(), _ defaults: UserDefaults = .standard) -> Note? {
        guard let note = notes(defaults)[listId], now.timeIntervalSince(note.at) < keep else { return nil }
        return note
    }

    static func add(_ new: [String: Note], _ defaults: UserDefaults = .standard) {
        guard !new.isEmpty else { return }
        var all = notes(defaults)
        for (listId, note) in new {
            if var old = all[listId] {
                old.count += note.count
                if old.who != note.who { old.who = nil }
                old.at = note.at
                all[listId] = old
            } else {
                all[listId] = note
            }
        }
        save(all, defaults)
    }

    /// Seen: the line goes once the list is closed.
    static func clear(_ listId: String, _ defaults: UserDefaults = .standard) {
        var all = notes(defaults)
        guard all.removeValue(forKey: listId) != nil else { return }
        save(all, defaults)
    }

    private static func save(_ notes: [String: Note], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(notes) { defaults.set(data, forKey: notesKey) }
    }
}
