import Foundation
import GRDB

/// Local changes not yet in the cloud backup.
struct PendingChanges {
    var items: [Item] = []
    var events: [ItemEvent] = []
    var lists: [ItemList] = []
    var entries: [ListEntry] = []
    var memories: [Memory] = []
    var habits: [Habit] = []
    var habitChecks: [HabitCheck] = []
    var schedules: [Schedule] = []
    var circles: [FriendCircle] = []
    var links: [ThingLink] = []
    /// Shared with friends: these go up as shared rows (see ItemStore+Shares), not to my backup.
    var sharedItems: [Item] = []
    var sharedLists: [ItemList] = []
    var sharedEntries: [ListEntry] = []
    var sharedClaims: [ListClaim] = []
    var sharedRatings: [ListRating] = []
    var sharedComments: [ListComment] = []
    /// Each shared event as last synced, to tell friends what changed ("Now 6:00 PM").
    var knownEvents: [String: SharedEvent] = [:]

    /// The backend takes at most 500 shared rows in one sync.
    static let sharedLimit = 400
    var sharedCount: Int {
        sharedItems.count + sharedLists.count + sharedEntries.count + sharedClaims.count
            + sharedRatings.count + sharedComments.count
    }

    /// The backend takes at most this many records (lists, entries, memories, habits,
    /// check-ins) in one sync; see MAX_ITEMS_PER_SYNC in backend/src/index.ts.
    static let recordLimit = 1000

    var recordCount: Int {
        lists.count + entries.count + memories.count + habits.count + habitChecks.count + schedules.count + circles.count
            + links.count
    }
    var isEmpty: Bool { items.isEmpty && events.isEmpty && recordCount == 0 && sharedCount == 0 }
    /// Hit a batch limit: there may be more to send.
    var wasFull: Bool {
        items.count >= 500 || events.count >= 2000 || recordCount >= Self.recordLimit || sharedCount >= Self.sharedLimit
    }
}

/// The store's side of sync. Rows carry a `needsSync` flag (database column only):
/// set on every local change, cleared once the server has the change.
extension ItemStore {
    /// Changed items (deleted ones included) and new events, oldest events first.
    func pendingChanges(itemLimit: Int = 500, eventLimit: Int = 2000) -> PendingChanges {
        do {
            return try database.dbQueue.read { db -> PendingChanges in
                var pending = PendingChanges(
                    items: try Item.fetchAll(
                        db, sql: "SELECT * FROM item WHERE needsSync = 1 AND id NOT IN (SELECT id FROM share) LIMIT ?",
                        arguments: [itemLimit]),
                    events: try ItemEvent.fetchAll(
                        db, sql: "SELECT * FROM itemEvent WHERE needsSync = 1 ORDER BY rowid LIMIT ?",
                        arguments: [eventLimit]))
                // Records share one budget, so a sync never sends more than the backend takes.
                pending.lists = try Self.unsynced(
                    ItemList.self, room: PendingChanges.recordLimit, db, where: "id NOT IN (SELECT id FROM share)")
                pending.entries = try Self.unsynced(
                    ListEntry.self, room: PendingChanges.recordLimit - pending.recordCount, db,
                    where: "listId NOT IN (SELECT id FROM share)")
                pending.memories = try Self.unsynced(Memory.self, room: PendingChanges.recordLimit - pending.recordCount, db)
                pending.habits = try Self.unsynced(Habit.self, room: PendingChanges.recordLimit - pending.recordCount, db)
                pending.habitChecks = try Self.unsynced(
                    HabitCheck.self, room: PendingChanges.recordLimit - pending.recordCount, db)
                pending.schedules = try Self.unsynced(
                    Schedule.self, room: PendingChanges.recordLimit - pending.recordCount, db)
                pending.circles = try Self.unsynced(
                    FriendCircle.self, room: PendingChanges.recordLimit - pending.recordCount, db)
                pending.links = try Self.unsynced(
                    ThingLink.self, room: PendingChanges.recordLimit - pending.recordCount, db)

                // Shared things I'm going to: changes go to everyone on them.
                let goingEvents = "SELECT id FROM share WHERE myStatus = 'going' AND kind = 'event'"
                let goingLists = "SELECT id FROM share WHERE myStatus = 'going' AND kind = 'list'"
                pending.sharedItems = try Self.unsynced(
                    Item.self, room: PendingChanges.sharedLimit, db, where: "id IN (\(goingEvents))")
                pending.sharedLists = try Self.unsynced(
                    ItemList.self, room: PendingChanges.sharedLimit - pending.sharedCount, db, where: "id IN (\(goingLists))")
                pending.sharedEntries = try Self.unsynced(
                    ListEntry.self, room: PendingChanges.sharedLimit - pending.sharedCount, db,
                    where: "listId IN (\(goingLists))")
                pending.sharedClaims = try Self.unsynced(
                    ListClaim.self, room: PendingChanges.sharedLimit - pending.sharedCount, db,
                    where: "listId IN (\(goingLists))")
                pending.sharedRatings = try Self.unsynced(
                    ListRating.self, room: PendingChanges.sharedLimit - pending.sharedCount, db,
                    where: "listId IN (\(goingLists))")
                pending.sharedComments = try Self.unsynced(
                    ListComment.self, room: PendingChanges.sharedLimit - pending.sharedCount, db,
                    where: "listId IN (\(goingLists))")
                if !pending.sharedItems.isEmpty {
                    for share in try Share.fetchAll(db, keys: pending.sharedItems.map(\.id)) {
                        pending.knownEvents[share.id] = share.event
                    }
                }
                return pending
            }
        } catch {
            print("wait.: failed to read pending changes: \(error)")
            return PendingChanges()
        }
    }

    /// Up to `room` rows of one record kind that the server doesn't have yet.
    private static func unsynced<Record: FetchableRecord & TableRecord>(
        _ type: Record.Type, room: Int, _ db: Database, where condition: String = "1"
    ) throws -> [Record] {
        guard room > 0 else { return [] }
        return try Record.fetchAll(
            db, sql: "SELECT * FROM \(Record.databaseTableName) WHERE needsSync = 1 AND \(condition) LIMIT ?",
            arguments: [room])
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
                         + (SELECT COUNT(*) FROM habit WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM habitCheck WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM schedule WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM friendCircle WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM thingLink WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM listClaim WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM listRating WHERE needsSync = 1)
                         + (SELECT COUNT(*) FROM listComment WHERE needsSync = 1)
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
                for item in pending.items + pending.sharedItems {
                    try db.execute(
                        sql: "UPDATE item SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [item.id, item.updatedAt])
                }
                for event in pending.events {
                    try db.execute(sql: "UPDATE itemEvent SET needsSync = 0 WHERE id = ?", arguments: [event.id])
                }
                for list in pending.lists + pending.sharedLists {
                    try db.execute(
                        sql: "UPDATE itemList SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [list.id, list.updatedAt])
                }
                for entry in pending.entries + pending.sharedEntries {
                    try db.execute(
                        sql: "UPDATE listEntry SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [entry.id, entry.updatedAt])
                }
                for claim in pending.sharedClaims {
                    try db.execute(
                        sql: "UPDATE listClaim SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [claim.id, claim.updatedAt])
                }
                for rating in pending.sharedRatings {
                    try db.execute(
                        sql: "UPDATE listRating SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [rating.id, rating.updatedAt])
                }
                for comment in pending.sharedComments {
                    try db.execute(
                        sql: "UPDATE listComment SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [comment.id, comment.updatedAt])
                }
                for memory in pending.memories {
                    try db.execute(
                        sql: "UPDATE memory SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [memory.id, memory.updatedAt])
                }
                for habit in pending.habits {
                    try db.execute(
                        sql: "UPDATE habit SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [habit.id, habit.updatedAt])
                }
                for check in pending.habitChecks {
                    try db.execute(
                        sql: "UPDATE habitCheck SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [check.id, check.updatedAt])
                }
                for schedule in pending.schedules {
                    try db.execute(
                        sql: "UPDATE schedule SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [schedule.id, schedule.updatedAt])
                }
                for circle in pending.circles {
                    try db.execute(
                        sql: "UPDATE friendCircle SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [circle.id, circle.updatedAt])
                }
                for link in pending.links {
                    try db.execute(
                        sql: "UPDATE thingLink SET needsSync = 0 WHERE id = ? AND updatedAt = ?",
                        arguments: [link.id, link.updatedAt])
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
                try db.execute(sql: "UPDATE habit SET needsSync = 1")
                try db.execute(sql: "UPDATE habitCheck SET needsSync = 1")
                try db.execute(sql: "UPDATE schedule SET needsSync = 1")
                try db.execute(sql: "UPDATE friendCircle SET needsSync = 1")
                try db.execute(sql: "UPDATE thingLink SET needsSync = 1")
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
        memories remoteMemories: [Memory] = [], habits remoteHabits: [Habit] = [],
        habitChecks remoteChecks: [HabitCheck] = [], schedules remoteSchedules: [Schedule] = [],
        circles remoteCircles: [FriendCircle] = [], links remoteLinks: [ThingLink] = []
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
                for remote in remoteHabits {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
                }
                for remote in remoteChecks {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
                }
                for remote in remoteSchedules {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
                }
                for remote in remoteCircles {
                    if try Self.takeRemote(remote, updatedAt: remote.updatedAt, db) { changed = true }
                }
                for remote in remoteLinks {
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
            let habits: [Habit]
            let habitChecks: [HabitCheck]
            let schedules: [Schedule]
            let circles: [FriendCircle]
            let links: [ThingLink]
        }
        let export = try database.dbQueue.read { db in
            Export(
                exportedAt: Date(),
                items: try Item.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                events: try ItemEvent.fetchAll(db, sql: "SELECT * FROM itemEvent ORDER BY rowid"),
                lists: try ItemList.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                listEntries: try ListEntry.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                memories: try Memory.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                habits: try Habit.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                habitChecks: try HabitCheck.filter(Column("deletedAt") == nil).order(Column("day")).fetchAll(db),
                schedules: try Schedule.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                circles: try FriendCircle.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                links: try ThingLink.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db))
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
