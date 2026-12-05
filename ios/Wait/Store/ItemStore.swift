import Foundation
import GRDB
import Observation

/// The app's source of items. Views read `items`; every change goes through
/// here so it is saved and logged as an ItemEvent.
@Observable
final class ItemStore {
    static let shared = ItemStore(database: .shared)

    private(set) var items: [Item] = []

    /// Called after every saved change, e.g. to re-plan notifications.
    @ObservationIgnored var onChange: (([Item]) -> Void)?

    private let database: AppDatabase
    private let calendar: Calendar

    init(database: AppDatabase, calendar: Calendar = .current) {
        self.database = database
        self.calendar = calendar
        reload()
    }

    func reload() {
        do {
            items = try database.dbQueue.read { db in
                try Item.fetchAll(db)
            }
        } catch {
            print("wait.: failed to load items: \(error)")
        }
    }

    // MARK: - Changes

    func add(_ item: Item) {
        write { db in
            try item.insert(db)
            try ItemEvent(itemId: item.id, kind: .created).insert(db)
        }
    }

    func update(_ item: Item) {
        mutate(item, event: .edited) { _ in }
    }

    func complete(_ item: Item) {
        mutate(item, event: .done) { item in
            item.status = .done
            item.completedAt = Date()
            item.nextCheckAt = nil
        }
    }

    func drop(_ item: Item) {
        mutate(item, event: .dropped) { item in
            item.status = .dropped
            item.nextCheckAt = nil
        }
    }

    func reopen(_ item: Item) {
        mutate(item, event: .reopened) { item in
            item.status = item.kind == .loop ? .waiting : .open
            item.completedAt = nil
        }
    }

    func addNote(_ item: Item, _ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate(item, event: .edited) { item in
            if let existing = item.note, !existing.isEmpty {
                item.note = existing + "\n" + trimmed
            } else {
                item.note = trimmed
            }
        }
    }

    func pushToTomorrow(_ item: Item) {
        let moved = item.movedToTomorrow(now: Date(), calendar: calendar)
        mutate(moved, event: .rescheduled) { _ in }
    }

    func delete(_ item: Item) {
        let id = item.id
        write { db in
            _ = try Item.deleteOne(db, key: id)
        }
    }

    // MARK: - Helpers

    private func mutate(_ item: Item, event: ItemEvent.Kind, _ change: (inout Item) -> Void) {
        var changed = item
        change(&changed)
        changed.updatedAt = Date()
        let saved = changed
        write { db in
            try saved.update(db)
            try ItemEvent(itemId: saved.id, kind: event).insert(db)
        }
    }

    private func write(_ updates: (Database) throws -> Void) {
        do {
            try database.dbQueue.write { db in
                try updates(db)
            }
        } catch {
            print("wait.: failed to save: \(error)")
        }
        reload()
        onChange?(items)
    }
}
