import Foundation
import GRDB

/// Shared lists (54): each person's own rating, and comments, as their own rows. On my
/// own lists a rating stays on the thing itself, as before.
extension ItemStore {
    /// A list where ratings go up as each person's own row: shared, and I'm on it.
    func rowsRatings(_ listId: String) -> Bool {
        share(for: listId)?.isGoing == true
    }

    /// Things with everyone's own rating rows laid over what's on the thing itself.
    static func withRatings(_ entries: [ListEntry], _ rows: [ListRating]) -> [ListEntry] {
        guard !rows.isEmpty else { return entries }
        let byEntry = Dictionary(grouping: rows, by: \.entryId)
        return entries.map { entry in
            guard let mine = byEntry[entry.id] else { return entry }
            var changed = entry
            var all = entry.ratings ?? [:]
            for row in mine {
                all[row.by] = row.deletedAt == nil && !row.scores.isEmpty ? row.scores : nil
            }
            changed.ratings = all.isEmpty ? nil : all
            if let newest = mine.filter({ $0.deletedAt == nil }).map(\.updatedAt).max(),
               newest > (entry.ratedAt ?? .distantPast) {
                changed.ratedAt = newest
            }
            return changed
        }
    }

    /// All my ratings of one thing (rating id → value); empty takes them all back.
    func setMyRatings(_ entry: ListEntry, _ values: [String: Int], now: Date = Date()) {
        guard let current = entries.first(where: { $0.id == entry.id }) else { return }
        let kept = values.filter { $0.value > 0 }
        if rowsRatings(current.listId) {
            let id = ListRating.id(entryId: current.id, by: personKey)
            var row = ratingRows.first { $0.id == id }
                ?? ListRating(listId: current.listId, entryId: current.id, by: personKey, scores: kept, now: now)
            row.scores = kept
            row.forAccount = current.forAccount
            row.deletedAt = kept.isEmpty ? now : nil
            row.updatedAt = now
            write { db in try Self.saveRecord(row, db) }
            return
        }
        var changed = current
        var all = current.ratings ?? [:]
        if personKey != "me" { all["me"] = nil }
        all[personKey] = kept.isEmpty ? nil : kept
        changed.ratings = all.isEmpty ? nil : all
        if !kept.isEmpty { changed.ratedAt = now }
        changed.updatedAt = now
        write { db in try Self.saveRecord(changed, db) }
    }

    /// When someone last rated it, if it came as their own row.
    func ratedAt(_ entry: ListEntry, by person: String) -> Date? {
        ratingRows.first { $0.id == ListRating.id(entryId: entry.id, by: person) && $0.deletedAt == nil }?.updatedAt
    }

    // MARK: Comments (54.2)

    /// Oldest first.
    func comments(on entry: ListEntry) -> [ListComment] {
        comments.filter { $0.entryId == entry.id }
    }

    func addComment(_ text: String, on entry: ListEntry, now: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let comment = ListComment(listId: entry.listId, entryId: entry.id, by: personKey, text: trimmed,
                                  forAccount: entry.forAccount, now: now)
        write { db in try Self.saveRecord(comment, db) }
    }

    /// Only my own.
    func deleteComment(_ comment: ListComment, now: Date = Date()) {
        guard comment.by == personKey else { return }
        var gone = comment
        gone.deletedAt = now
        gone.updatedAt = now
        write { db in try Self.saveRecord(gone, db) }
    }
}
