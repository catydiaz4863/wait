import Foundation
import GRDB

/// Gone means gone (51): only what you chose to keep stays.
/// - On a list that doesn't keep what's done, checked-off things show under "Done today"
///   and leave the next day.
/// - Anything deleted is erased from this phone about a week later, once the backup has
///   heard about it (the server erases its copy then too: backend/src/sweep.ts).
extension ItemStore {
    /// How long a delete is kept so other phones hear about it.
    static let eraseAfter: TimeInterval = 7 * 24 * 60 * 60

    /// Things checked off before today, on lists that don't keep what's done.
    func leftoverDone(now: Date = Date(), calendar: Calendar = .current) -> [ListEntry] {
        let today = calendar.startOfDay(for: now)
        let leaving = Set(lists.filter { list in
            // A friend's look-only list isn't mine to change.
            !list.keepsDone && !(share(for: list.id)?.looksOnly ?? false)
        }.map(\.id))
        return entries.filter { entry in
            entry.isDone && entry.lovedAt == nil && leaving.contains(entry.listId) && (entry.doneAt ?? entry.updatedAt) < today
        }
    }

    func clearYesterdaysDone(now: Date = Date(), calendar: Calendar = .current) {
        let old = leftoverDone(now: now, calendar: calendar)
        guard !old.isEmpty else { return }
        write { db in
            for entry in old {
                var gone = entry
                gone.deletedAt = now
                gone.updatedAt = now
                try Self.saveRecord(gone, db)
            }
        }
    }

    /// Deleted over a week ago: erased for good. Signed in, only once the backup has the
    /// delete (so other phones hear about it); signed out, there's no backup to wait for.
    func eraseOldDeletes(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Self.eraseAfter)
        let synced = personKey == "me" ? "" : " AND needsSync = 0"
        let old = "deletedAt IS NOT NULL AND deletedAt < ?\(synced)"
        do {
            try database.dbQueue.write { db in
                for table in ["itemList", "listEntry", "memory", "habit", "habitCheck", "schedule", "friendCircle", "thingLink", "listClaim", "listRating", "listComment"] {
                    try db.execute(sql: "DELETE FROM \(table) WHERE \(old)", arguments: [cutoff])
                }
                try db.execute(sql: "DELETE FROM itemEvent WHERE itemId IN (SELECT id FROM item WHERE \(old))", arguments: [cutoff])
                try db.execute(sql: "DELETE FROM item WHERE \(old)", arguments: [cutoff])
            }
        } catch {
            print("wait.: couldn't erase old deletes: \(error)")
        }
    }
}
