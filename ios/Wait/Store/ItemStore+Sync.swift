import Foundation
import GRDB

/// Local changes not yet in the cloud backup.
struct PendingChanges {
    var items: [Item] = []
    var events: [ItemEvent] = []

    var isEmpty: Bool { items.isEmpty && events.isEmpty }
}

/// The store's side of sync. Rows carry a `needsSync` flag (database column only):
/// set on every local change, cleared once the server has the change.
extension ItemStore {
    /// Changed items (deleted ones included) and new events, oldest events first.
    func pendingChanges(itemLimit: Int = 500, eventLimit: Int = 2000) -> PendingChanges {
        do {
            return try database.dbQueue.read { db in
                PendingChanges(
                    items: try Item.fetchAll(
                        db, sql: "SELECT * FROM item WHERE needsSync = 1 LIMIT ?", arguments: [itemLimit]),
                    events: try ItemEvent.fetchAll(
                        db, sql: "SELECT * FROM itemEvent WHERE needsSync = 1 ORDER BY rowid LIMIT ?",
                        arguments: [eventLimit])
                )
            }
        } catch {
            print("wait.: failed to read pending changes: \(error)")
            return PendingChanges()
        }
    }

    var hasPendingChanges: Bool {
        do {
            let count = try database.dbQueue.read { db in
                try Int.fetchOne(db, sql: """
                    SELECT (SELECT COUNT(*) FROM item WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM itemEvent WHERE needsSync = 1)
                    """)
            }
            return (count ?? 0) > 0
        } catch {
            return false
        }
    }

    /// The server has these. An item edited again since it was read stays pending.
    func markSynced(_ pending: PendingChanges) {
        do {
            try database.dbQueue.write { db in
                for item in pending.items {
                    try db.execute(
                        sql: "UPDATE item SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [item.id, item.updatedAt])
                }
                for event in pending.events {
                    try db.execute(sql: "UPDATE itemEvent SET needsSync = 0 WHERE id = ?", arguments: [event.id])
                }
            }
        } catch {
            print("wait.: failed to mark synced: \(error)")
        }
    }

    /// Everything uploads again on the next sync (new or reset backup).
    func markAllForSync() {
        do {
            try database.dbQueue.write { db in
                try db.execute(sql: "UPDATE item SET needsSync = 1")
                try db.execute(sql: "UPDATE itemEvent SET needsSync = 1")
            }
        } catch {
            print("wait.: failed to mark everything for sync: \(error)")
        }
    }

    /// Takes in what the server sent. The newest edit wins; a tie keeps the phone's copy.
    /// Returns true if anything changed.
    @discardableResult
    func applyRemote(items remoteItems: [Item], events remoteEvents: [ItemEvent]) -> Bool {
        let changed: Bool
        do {
            changed = try database.dbQueue.write { db -> Bool in
                var changed = false
                for remote in remoteItems {
                    if let local = try Item.fetchOne(db, key: remote.id) {
                        // Dates go through text with millisecond precision: ignore anything finer.
                        guard remote.updatedAt.timeIntervalSince(local.updatedAt) > 0.0005 else { continue }
                        try remote.update(db)
                    } else {
                        try remote.insert(db)
                    }
                    try db.execute(sql: "UPDATE item SET needsSync = 0 WHERE id = ?", arguments: [remote.id])
                    changed = true
                }
                for event in remoteEvents {
                    guard try Item.exists(db, key: event.itemId),
                          try !ItemEvent.exists(db, key: event.id) else { continue }
                    try event.insert(db)
                    try db.execute(sql: "UPDATE itemEvent SET needsSync = 0 WHERE id = ?", arguments: [event.id])
                }
                return changed
            }
        } catch {
            print("wait.: failed to apply synced changes: \(error)")
            return false
        }
        if changed {
            reload()
            onChange?(items)
        }
        return changed
    }

    /// All my data (deleted items left out) as pretty JSON.
    func exportJSON() throws -> Data {
        struct Export: Encodable {
            let exportedAt: Date
            let items: [Item]
            let events: [ItemEvent]
        }
        let export = try database.dbQueue.read { db in
            Export(
                exportedAt: Date(),
                items: try Item.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                events: try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid"))
        }
        let encoder = SyncWire.makeEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }

    /// Writes the export to a temporary file, ready to share.
    func writeExportFile(now: Date = Date()) throws -> URL {
        let day = now.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wait-export-\(day).json")
        try exportJSON().write(to: url, options: .atomic)
        return url
    }
}
