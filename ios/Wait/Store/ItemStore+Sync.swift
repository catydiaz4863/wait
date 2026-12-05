import Foundation
import GRDB

/// Local changes not yet in the cloud backup.
struct PendingChanges {
    var items: [Item] = []
    var events: [ItemEvent] = []
    var lists: [ItemList] = []
    var entries: [ListEntry] = []
    var memories: [Memory] = []

    var isEmpty: Bool { items.isEmpty && events.isEmpty && lists.isEmpty && entries.isEmpty && memories.isEmpty }
    /// Hit a batch limit: there may be more to send.
    var wasFull: Bool { items.count >= 500 || events.count >= 2000 || lists.count >= 200 || entries.count >= 800
        || memories.count >= 200 }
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
                        arguments: [eventLimit]),
                    lists: try ItemList.fetchAll(db, sql: "SELECT * FROM itemList WHERE needsSync = 1 LIMIT 200"),
                    entries: try ListEntry.fetchAll(db, sql: "SELECT * FROM listEntry WHERE needsSync = 1 LIMIT 800"),
                    memories: try Memory.fetchAll(db, sql: "SELECT * FROM memory WHERE needsSync = 1 LIMIT 200")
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
                         + (SELECT COUNT(*) FROM itemList WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM listEntry WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM memory WHERE needsSync = 1)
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
                for list in pending.lists {
                    try db.execute(
                        sql: "UPDATE itemList SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [list.id, list.updatedAt])
                }
                for entry in pending.entries {
                    try db.execute(
                        sql: "UPDATE listEntry SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [entry.id, entry.updatedAt])
                }
                for memory in pending.memories {
                    try db.execute(
                        sql: "UPDATE memory SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [memory.id, memory.updatedAt])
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
                try db.execute(sql: "UPDATE itemList SET needsSync = 1")
                try db.execute(sql: "UPDATE listEntry SET needsSync = 1")
                try db.execute(sql: "UPDATE memory SET needsSync = 1")
            }
        } catch {
            print("wait.: failed to mark everything for sync: \(error)")
        }
    }

    /// Takes in what the server sent. The newest edit wins; a tie keeps the phone's copy.
    /// Returns true if anything changed.
    @discardableResult
    func applyRemote(
        items remoteItems: [Item], events remoteEvents: [ItemEvent],
        lists remoteLists: [ItemList] = [], entries remoteEntries: [ListEntry] = [],
        memories remoteMemories: [Memory] = []
    ) -> Bool {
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
                for remote in remoteLists {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
                }
                for remote in remoteEntries {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
                }
                for remote in remoteMemories {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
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

    /// Newest edit wins (a tie keeps the phone's copy). True if it was taken.
    private static func takeRemote<Record: FetchableRecord & PersistableRecord & Identifiable>(
        _ remote: Record, updatedAt: Date, _ db: Database
    ) throws -> Bool where Record.ID == String {
        let localUpdated = try Date.fetchOne(
            db, sql: "SELECT updatedAt FROM \(Record.databaseTableName) WHERE id = ?", arguments: [remote.id])
        if let localUpdated, updatedAt.timeIntervalSince(localUpdated) <= 0.0005 { return false }
        try remote.save(db)
        try db.execute(
            sql: "UPDATE \(Record.databaseTableName) SET needsSync = 0 WHERE id = ?", arguments: [remote.id])
        return true
    }

    /// All my data (deleted items left out) as pretty JSON.
    func exportJSON() throws -> Data {
        struct Export: Encodable {
            let exportedAt: Date
            let items: [Item]
            let events: [ItemEvent]
            let lists: [ItemList]
            let listEntries: [ListEntry]
            let memories: [Memory]
        }
        let export = try database.dbQueue.read { db in
            Export(
                exportedAt: Date(),
                items: try Item.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                events: try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid"),
                lists: try ItemList.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                listEntries: try ListEntry.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                memories: try Memory.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db))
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
