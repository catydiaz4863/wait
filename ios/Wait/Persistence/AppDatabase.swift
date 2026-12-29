import Foundation
import GRDB

/// The on-device SQLite database. Its schema mirrors what Cloudflare D1
/// (also SQLite) holds as a backup.
final class AppDatabase {
    static let shared: AppDatabase = {
        do {
            return try AppDatabase.makeShared()
        } catch {
            fatalError("wait.: could not open the database: \(error)")
        }
    }()

    let dbQueue: DatabaseQueue

    init(_ dbQueue: DatabaseQueue) throws {
        self.dbQueue = dbQueue
        try Self.migrator.migrate(dbQueue)
    }

    /// An in-memory database, for tests and previews.
    static func empty() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue())
    }

    /// Test mode's own database, next to the real one. Never synced. See TestMode.
    static let testing: AppDatabase = {
        do {
            return try AppDatabase.onDisk("wait-test.sqlite")
        } catch {
            fatalError("wait.: could not open the test database: \(error)")
        }
    }()

    private static func makeShared() throws -> AppDatabase {
        try onDisk("wait.sqlite")
    }

    private static func onDisk(_ file: String) throws -> AppDatabase {
        let folder = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try AppDatabase(DatabaseQueue(path: folder.appendingPathComponent(file).path))
    }

    /// Deletes every row of every table, for good. Only for test mode's database.
    func eraseEverything() throws {
        try dbQueue.write { db in
            let tables = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                """)
            for table in tables {
                try db.execute(sql: "DELETE FROM \"\(table)\"")
            }
        }
    }

    /// Never edit a migration once it has shipped to the phone: add a new one.
    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1-items") { db in
            try db.create(table: "item") { t in
                t.primaryKey("id", .text)
                t.column("title", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("importance", .text).notNull()
                t.column("firmness", .text).notNull()
                t.column("status", .text).notNull().indexed()
                t.column("timePrecision", .text).notNull()
                t.column("startAt", .datetime).indexed()
                t.column("endAt", .datetime)
                t.column("partOfDay", .text)
                t.column("waitingOn", .text)
                t.column("note", .text)
                t.column("nextCheckAt", .datetime).indexed()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("completedAt", .datetime)
            }

            try db.create(table: "itemEvent") { t in
                t.primaryKey("id", .text)
                t.column("itemId", .text).notNull().indexed()
                    .references("item", onDelete: .cascade)
                t.column("kind", .text).notNull()
                t.column("at", .datetime).notNull()
                t.column("detail", .text)
            }
        }

        migrator.registerMigration("v2-resurfacing") { db in
            try db.alter(table: "item") { t in
                t.add(column: "resurfaceCount", .integer).notNull().defaults(to: 0)
            }
        }

        migrator.registerMigration("v3-sync") { db in
            // needsSync = 1: changed on this phone, not yet in the cloud backup.
            // Defaults to 1 so everything already on the phone uploads once.
            try db.alter(table: "item") { t in
                t.add(column: "deletedAt", .datetime)
                t.add(column: "needsSync", .boolean).notNull().defaults(to: true)
            }
            try db.alter(table: "itemEvent") { t in
                t.add(column: "needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        migrator.registerMigration("v4-private") { db in
            try db.alter(table: "item") { t in
                t.add(column: "keepPrivate", .boolean)
            }
        }

        migrator.registerMigration("v5-details") { db in
            try db.alter(table: "item") { t in
                t.add(column: "location", .text)
                t.add(column: "people", .text)  // JSON array of names
            }
        }

        migrator.registerMigration("v6-lists") { db in
            // No foreign key from entries to lists: they can arrive from sync in any order.
            try db.create(table: "itemList") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("icon", .text)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
            try db.create(table: "listEntry") { t in
                t.primaryKey("id", .text)
                t.column("listId", .text).notNull().indexed()
                t.column("text", .text).notNull()
                t.column("store", .text)
                t.column("note", .text)
                t.column("isDone", .boolean).notNull()
                t.column("doneAt", .datetime)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        migrator.registerMigration("v7-memory") { db in
            try db.create(table: "memory") { t in
                t.primaryKey("id", .text)
                t.column("text", .text).notNull()
                t.column("category", .text).notNull()
                t.column("source", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        migrator.registerMigration("v8-habits") { db in
            try db.create(table: "habit") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("emoji", .text).notNull()
                t.column("perWeek", .integer).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
            try db.create(table: "habitCheck") { t in
                t.primaryKey("id", .text)
                t.column("habitId", .text).notNull().indexed()
                t.column("day", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        migrator.registerMigration("v9-repeats") { db in
            try db.alter(table: "item") { t in
                t.add(column: "repeatRule", .text)  // JSON
                t.add(column: "seriesId", .text)
            }
            try db.create(index: "item_on_seriesId", on: "item", columns: ["seriesId"])
        }

        migrator.registerMigration("v10-places") { db in
            try db.alter(table: "item") { t in
                t.add(column: "place", .text)  // JSON
            }
            try db.alter(table: "listEntry") { t in
                t.add(column: "place", .text)  // JSON
            }
        }

        migrator.registerMigration("v11-habit-places") { db in
            try db.alter(table: "habit") { t in
                t.add(column: "place", .text)  // JSON
            }
        }

        migrator.registerMigration("v12-loved") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "lovedAt", .datetime)
            }
        }

        migrator.registerMigration("v13-deadlines") { db in
            try db.alter(table: "item") { t in
                t.add(column: "dueAt", .datetime)
                t.add(column: "area", .text)
                t.add(column: "sessionFor", .text)
            }
            try db.create(index: "item_on_sessionFor", on: "item", columns: ["sessionFor"])
        }

        migrator.registerMigration("v14-list-stores") { db in
            try db.alter(table: "itemList") { t in
                t.add(column: "stores", .text)  // JSON array of store names
            }
        }

        migrator.registerMigration("v15-schedules") { db in
            try db.create(table: "schedule") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("area", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("week", .text).notNull()      // JSON
                t.column("rotation", .text)            // JSON
                t.column("shifts", .text).notNull()    // JSON
                t.column("offDays", .text).notNull()   // JSON
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        migrator.registerMigration("v16-habit-times") { db in
            try db.alter(table: "habit") { t in
                t.add(column: "usualStart", .integer)
                t.add(column: "usualEnd", .integer)
                t.add(column: "usualDays", .text)  // JSON
                t.add(column: "onCalendar", .boolean)
                t.add(column: "usualPlace", .text)
            }
        }

        // Events and lists shared with friends (see Share). Not synced as rows of their
        // own: the server sends them with every sync.
        migrator.registerMigration("v17-shares") { db in
            try db.create(table: "share") { t in
                t.primaryKey("id", .text)
                t.column("kind", .text).notNull()
                t.column("createdBy", .text).notNull()
                t.column("myStatus", .text).notNull()
                t.column("members", .text).notNull()       // JSON
                t.column("nudgesForMe", .text).notNull()   // JSON
                t.column("myNudges", .text).notNull()      // JSON
                t.column("event", .text)                   // JSON
                t.column("listName", .text)
            }
        }

        // Per-item reminders and "keep reminding me" (see Logic/Reminders.swift).
        migrator.registerMigration("v18-reminders") { db in
            try db.alter(table: "item") { t in
                t.add(column: "reminders", .text)  // JSON
                t.add(column: "keepReminding", .integer)
            }
        }

        // My circles of friends (see FriendCircle). Only I see them.
        migrator.registerMigration("v19-circles") { db in
            try db.create(table: "friendCircle") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("emoji", .text).notNull()
                t.column("members", .text).notNull()  // JSON array of friend ids
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        // Can't go / didn't go, kept crossed out on the calendar (see Item.crossedOut).
        migrator.registerMigration("v20-crossed-out") { db in
            try db.alter(table: "item") { t in
                t.add(column: "crossedOut", .boolean)
            }
        }

        // A schedule's color on the calendar (38.8). Nil = the default for its kind.
        migrator.registerMigration("v21-schedule-color") { db in
            try db.alter(table: "schedule") { t in
                t.add(column: "color", .text)
            }
        }

        // Lists that do more (48): gone or keep when done, and pinned to the top.
        migrator.registerMigration("v22-list-types") { db in
            try db.alter(table: "itemList") { t in
                t.add(column: "style", .text)
                t.add(column: "pinnedAt", .datetime)
            }
        }

        // Add-ons (48.3): ratings, tags, links, quantity, for who.
        migrator.registerMigration("v23-list-add-ons") { db in
            try db.alter(table: "itemList") { t in
                t.add(column: "addOns", .text)  // JSON
            }
            try db.alter(table: "listEntry") { t in
                t.add(column: "ratings", .text)  // JSON
                t.add(column: "ratedAt", .datetime)
                t.add(column: "tags", .text)  // JSON array
                t.add(column: "link", .text)
                t.add(column: "quantity", .integer)
                t.add(column: "forWho", .text)
                t.add(column: "together", .boolean)
            }
        }

        // Shared lists (48.4, 48.10, 48.11): who did what, gifts for someone, claims,
        // and lists the others can only look at.
        migrator.registerMigration("v24-list-sharing") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "addedBy", .text)
                t.add(column: "doneBy", .text)
                t.add(column: "forAccount", .text)
            }
            try db.alter(table: "share") { t in
                t.add(column: "viewOnly", .boolean)
            }
            try db.create(table: "listClaim") { t in
                t.primaryKey("id", .text)
                t.column("listId", .text).notNull().indexed()
                t.column("entryId", .text).notNull()
                t.column("by", .text).notNull()
                t.column("forAccount", .text)
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        // What a list is for (50): picked, never guessed. Nil on every list from before.
        migrator.registerMigration("v25-list-purpose") { db in
            try db.alter(table: "itemList") { t in
                t.add(column: "purpose", .text)
                t.add(column: "purposeBy", .text)
                t.add(column: "purposeAt", .datetime)
            }
        }

        // Lists, simple (51): where a thing is, in my own words ("the truck behind Shell").
        migrator.registerMigration("v26-list-entry-location") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "location", .text)
            }
        }

        // Make your own fields (53): each thing's values, as JSON.
        migrator.registerMigration("v27-list-entry-fields") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "fieldValues", .text)
            }
        }

        // Shared lists (54): each person's own rating, and comments, as their own rows.
        migrator.registerMigration("v28-list-ratings-comments") { db in
            try db.create(table: "listRating") { t in
                t.primaryKey("id", .text)
                t.column("listId", .text).notNull().indexed()
                t.column("entryId", .text).notNull()
                t.column("by", .text).notNull()
                t.column("scores", .text).notNull()  // JSON
                t.column("forAccount", .text)
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
            try db.create(table: "listComment") { t in
                t.primaryKey("id", .text)
                t.column("listId", .text).notNull().indexed()
                t.column("entryId", .text).notNull()
                t.column("by", .text).notNull()
                t.column("text", .text).notNull()
                t.column("forAccount", .text)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        // Stages (55): where each thing is.
        migrator.registerMigration("v29-list-entry-stage") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "stage", .text)
            }
        }

        // Prices and recipes (59): a price and a guess (cents), ingredients and steps (JSON).
        migrator.registerMigration("v30-list-entry-price-recipe") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "price", .integer)
                t.add(column: "priceGuess", .integer)
                t.add(column: "ingredients", .text)
                t.add(column: "steps", .text)
                t.add(column: "minutes", .integer)
                t.add(column: "serves", .integer)
            }
        }

        // Pictures (64): the name of a photo saved on this phone.
        migrator.registerMigration("v31-list-entry-photo") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "photo", .text)
            }
        }

        migrator.registerMigration("v32-list-entry-day") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "day", .text)
            }
        }

        // "+1 Cooked it" (55.8): how many times, and the last time.
        migrator.registerMigration("v33-list-entry-times-done") { db in
            try db.alter(table: "listEntry") { t in
                t.add(column: "timesDone", .integer)
                t.add(column: "lastDoneAt", .datetime)
            }
        }

        // Habit notes (the steps of a routine) and my own order.
        migrator.registerMigration("v34-habit-notes-order") { db in
            try db.alter(table: "habit") { t in
                t.add(column: "notes", .text)
                t.add(column: "position", .double)
            }
        }

        // Linked: two things that go together (a to-do for a plan, a list on a trip).
        migrator.registerMigration("v35-links") { db in
            try db.create(table: "thingLink") { t in
                t.primaryKey("id", .text)
                t.column("fromKind", .text).notNull()
                t.column("fromId", .text).notNull().indexed()
                t.column("toKind", .text).notNull()
                t.column("toId", .text).notNull().indexed()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
                t.column("needsSync", .boolean).notNull().defaults(to: true)
            }
        }

        // A removed schedule keeps its past hours on the calendar (W4).
        migrator.registerMigration("v36-schedule-ended") { db in
            try db.alter(table: "schedule") { t in
                t.add(column: "endedOn", .text)
            }
        }

        return migrator
    }
}
