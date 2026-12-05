import Foundation
import GRDB

/// Lists: groceries, restaurants to try, packing… Same rules as items: every
/// change is saved, marked for sync, and deletes are soft so they reach the backup.
extension ItemStore {
    // MARK: Reading

    /// What's on a list: open things first (oldest first), then the checked-off ones.
    func entries(in list: ItemList) -> [ListEntry] {
        let mine = entries.filter { $0.listId == list.id }
        return mine.filter { !$0.isDone } + mine.filter(\.isDone).sorted { ($0.doneAt ?? $0.updatedAt) > ($1.doneAt ?? $1.updatedAt) }
    }

    func openCount(in list: ItemList) -> Int {
        entries.filter { $0.listId == list.id && !$0.isDone }.count
    }

    // MARK: Lists

    @discardableResult
    func createList(name: String, kind: ItemList.Kind = .general, icon: String? = nil) -> ItemList {
        let list = ItemList(name: name.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, icon: icon)
        write { db in try list.insert(db) }
        return list
    }

    func update(_ list: ItemList) {
        var changed = list
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    /// Deletes the list and everything on it.
    func delete(_ list: ItemList) {
        let stamp = Date()
        let doomed = entries.filter { $0.listId == list.id }
        write { db in
            var gone = list
            gone.deletedAt = stamp
            gone.updatedAt = stamp
            try Self.saveRecord(gone, db)
            for entry in doomed {
                var goneEntry = entry
                goneEntry.deletedAt = stamp
                goneEntry.updatedAt = stamp
                try Self.saveRecord(goneEntry, db)
            }
        }
    }

    // MARK: Entries

    @discardableResult
    func addEntry(_ text: String, to list: ItemList, store: String? = nil, note: String? = nil) -> ListEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let entry = ListEntry(listId: list.id, text: trimmed, store: Self.nonEmpty(store), note: Self.nonEmpty(note))
        write { db in try entry.insert(db) }
        return entry
    }

    func update(_ entry: ListEntry) {
        var changed = entry
        changed.store = Self.nonEmpty(entry.store)
        changed.note = Self.nonEmpty(entry.note)
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    func toggle(_ entry: ListEntry) {
        var changed = entry
        changed.isDone.toggle()
        changed.doneAt = changed.isDone ? Date() : nil
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    func delete(_ entry: ListEntry) {
        var gone = entry
        gone.deletedAt = Date()
        gone.updatedAt = Date()
        write { db in try Self.saveRecord(gone, db) }
    }

    /// Removes the checked-off things from a list.
    func clearDone(in list: ItemList) {
        let stamp = Date()
        let done = entries.filter { $0.listId == list.id && $0.isDone }
        guard !done.isEmpty else { return }
        write { db in
            for entry in done {
                var gone = entry
                gone.deletedAt = stamp
                gone.updatedAt = stamp
                try Self.saveRecord(gone, db)
            }
        }
    }

    // MARK: Helpers

    /// Saves a changed list or entry and marks it for the next sync.
    static func saveRecord<Record: PersistableRecord & Identifiable>(_ record: Record, _ db: Database) throws
    where Record.ID == String {
        try record.save(db)
        try db.execute(
            sql: "UPDATE \(Record.databaseTableName) SET needsSync = 1 WHERE id = ?", arguments: [record.id])
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
