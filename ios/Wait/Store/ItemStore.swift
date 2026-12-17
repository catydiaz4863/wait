import Foundation
import GRDB
import Observation

/// The app's source of items. Views read `items`; every change goes through
/// here so it is saved and logged as an ItemEvent.
@Observable
final class ItemStore {
    /// The real database, or test mode's if I left it on. See TestMode.
    static let shared: ItemStore = {
        let store = ItemStore(database: TestMode.isOn ? .testing : .shared)
        store.isTesting = TestMode.isOn
        return store
    }()

    /// Test mode: a separate database that never syncs and never schedules notifications.
    private(set) var isTesting = false

    private(set) var items: [Item] = []
    /// My lists and everything on them (deleted ones left out). See ItemStore+Lists.
    private(set) var lists: [ItemList] = []
    private(set) var entries: [ListEntry] = []
    /// What wait. knows about me (deleted ones left out). See ItemStore+Memory.
    private(set) var memories: [Memory] = []
    /// Habits I'm building and the days I did them (deleted ones left out). See ItemStore+Habits.
    private(set) var habits: [Habit] = []
    private(set) var habitChecks: [HabitCheck] = []
    /// Work and school hours (deleted ones left out). See ItemStore+Schedules.
    private(set) var schedules: [Schedule] = []
    /// Events and lists shared with friends: who's on them, invites, nudges. See ItemStore+Shares.
    private(set) var shares: [Share] = []

    /// Called after every saved change, e.g. to re-plan notifications.
    @ObservationIgnored var onChange: (([Item]) -> Void)?
    /// "Now", replaceable in tests.
    @ObservationIgnored var clock: () -> Date = { Date() }

    @ObservationIgnored private(set) var database: AppDatabase
    private let calendar: Calendar

    init(database: AppDatabase, calendar: Calendar = .current) {
        self.database = database
        self.calendar = calendar
        reload()
    }

    /// Test mode on or off (see TestMode).
    func swapDatabase(_ database: AppDatabase, testing: Bool) {
        self.database = database
        isTesting = testing
        reload()
    }

    func reload() {
        do {
            (items, lists, entries, memories, habits, habitChecks, schedules, shares) = try database.dbQueue.read { db in
                (
                    try Item.filter(Column("deletedAt") == nil).fetchAll(db),
                    try ItemList.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                    try ListEntry.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                    try Memory.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                    try Habit.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                    try HabitCheck.filter(Column("deletedAt") == nil).order(Column("day")).fetchAll(db),
                    try Schedule.filter(Column("deletedAt") == nil).order(Column("createdAt")).fetchAll(db),
                    try Share.fetchAll(db)
                )
            }
        } catch {
            print("wait.: failed to load items: \(error)")
        }
    }

    // MARK: - Changes

    func add(_ item: Item) {
        add([item])
    }

    /// Several at once (one save, one re-plan). `detail` is logged on each
    /// "created" event, e.g. "ai" for things wait. understood from a capture.
    func add(_ newItems: [Item], detail: String? = nil) {
        guard !newItems.isEmpty else { return }
        write { db in
            for item in newItems {
                try item.insert(db)
                try ItemEvent(itemId: item.id, kind: .created, detail: detail).insert(db)
            }
        }
    }

    func update(_ item: Item) {
        // A new day or time is a move (Patterns counts these).
        let before = items.first { $0.id == item.id }
        let moved = before.map {
            $0.startAt != item.startAt || $0.timePrecision != item.timePrecision || $0.partOfDay != item.partOfDay
        } ?? false
        mutate(item, event: moved ? .rescheduled : .edited) { _ in }
    }

    func complete(_ item: Item) {
        mutate(item, event: .done) { item in
            item.status = .done
            item.completedAt = Date()
            item.nextCheckAt = nil
        }
        // A session of a habit ("Gym 5–6") counts for the habit, on the day it was.
        if let habit = Habits.habit(for: item.title, in: habits) {
            setCheck(habit, on: min(item.startAt ?? Date(), Date()), checked: true)
        }
    }

    func drop(_ item: Item) {
        mutate(item, event: .dropped) { item in
            item.status = .dropped
            item.nextCheckAt = nil
        }
    }

    /// "Missed it" after a plan: it's dropped, and "Reschedule …" goes on my to-dos.
    func missed(_ item: Item) {
        drop(item)
        add(Item(title: "Reschedule \(item.title)", importance: .must))
    }

    func reopen(_ item: Item) {
        mutate(item, event: .reopened) { item in
            item.status = item.kind == .loop ? .waiting : .open
            item.completedAt = nil
        }
    }

    /// "Not now" / "Still waiting" / "Not yet" from a resurfacing notification.
    func notNow(_ item: Item) {
        let updated = Resurfacing.notNow(item, now: Date(), calendar: calendar)
        mutate(updated, event: .rescheduled) { _ in }
    }

    /// "Keep it" on the final ask.
    func keep(_ item: Item) {
        let updated = Resurfacing.keep(item, now: Date(), calendar: calendar)
        mutate(updated, event: .rescheduled) { _ in }
    }

    /// "Let the nice stuff go" from the evening sweep: drops today's leftover nice-to-haves.
    func letNiceGo(now: Date = Date()) {
        let leftovers = Agenda.build(from: items, now: now, calendar: calendar).today
            .filter { $0.importance == .nice }
        guard !leftovers.isEmpty else { return }
        let stamp = Date()
        write { db in
            for item in leftovers {
                var dropped = item
                dropped.status = .dropped
                dropped.nextCheckAt = nil
                dropped.updatedAt = stamp
                try saveItem(dropped, db)
                try ItemEvent(itemId: dropped.id, kind: .dropped, detail: "let go").insert(db)
            }
        }
    }

    /// Applies the leftover rules (missed nice-to-haves, spaced check-ins, quiet drops).
    /// Run whenever the app wakes up.
    func runMaintenance(now: Date = Date()) {
        reload()
        let changes = Resurfacing.maintain(items: items, now: now, calendar: calendar)
        guard !changes.isEmpty else { return }
        let stamp = Date()
        write { db in
            for change in changes {
                var item = change.item
                item.updatedAt = stamp
                try saveItem(item, db)
                try ItemEvent(itemId: item.id, kind: change.event, detail: "auto").insert(db)
            }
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

    /// "⏰ 15 min": the to-do moves to 15 minutes from now (and pings again then).
    func snooze(_ item: Item, by interval: TimeInterval = NotificationRules.standard.snooze, now: Date = Date()) {
        let newStart = now.addingTimeInterval(interval)
        mutate(item, event: .rescheduled) { item in
            if let start = item.startAt, let end = item.endAt {
                item.endAt = newStart.addingTimeInterval(end.timeIntervalSince(start))
            }
            item.timePrecision = .exact
            item.startAt = newStart
        }
    }

    func pushToTomorrow(_ item: Item) {
        let moved = item.movedToTomorrow(now: Date(), calendar: calendar)
        mutate(moved, event: .rescheduled) { _ in }
    }

    /// Hides the item. It stays in the database so the delete reaches the backup.
    func delete(_ item: Item) {
        delete([item])
    }

    func delete(_ doomed: [Item]) {
        guard !doomed.isEmpty else { return }
        let stamp = Date()
        write { db in
            for item in doomed {
                var deleted = item
                deleted.deletedAt = stamp
                deleted.nextCheckAt = nil
                deleted.updatedAt = stamp
                try saveItem(deleted, db)
                try ItemEvent(itemId: deleted.id, kind: .deleted).insert(db)
            }
        }
    }

    // MARK: - Capture

    /// Saves everything one capture did in one go. Events are marked `detail` ("ai").
    func applyCapture(_ result: CaptureResult, detail: String = "ai") {
        guard !result.isEmpty else { return }
        write { db in
            for item in result.created {
                try item.insert(db)
                try ItemEvent(itemId: item.id, kind: .created, detail: detail).insert(db)
            }
            for change in result.changes {
                try saveItem(change.after, db)
                try ItemEvent(itemId: change.after.id, kind: change.event, detail: detail).insert(db)
            }
            for list in result.newLists {
                try list.insert(db)
            }
            for change in result.listChanges {
                try Self.saveRecord(change.after, db)
            }
            for memory in result.remembered {
                try memory.insert(db)
            }
            let stamp = Date()
            for memory in result.forgotten {
                var gone = memory
                gone.deletedAt = stamp
                gone.updatedAt = stamp
                try Self.saveRecord(gone, db)
            }
            for edit in result.habitEdits {
                try Self.saveRecord(edit.after, db)
            }
            for change in result.habitChanges {
                try Self.setHabitCheck(change.habit, day: change.day, checked: change.checked, at: stamp, db)
            }
            for change in result.scheduleChanges {
                try Self.saveRecord(change.after, db)
            }
        }
    }

    /// Undo for a capture: new items go away, changed ones go back to how they were.
    func undoCapture(_ result: CaptureResult) {
        guard !result.isEmpty else { return }
        let stamp = Date()
        write { db in
            for item in result.created {
                var deleted = item
                deleted.deletedAt = stamp
                deleted.nextCheckAt = nil
                deleted.updatedAt = stamp
                try saveItem(deleted, db)
                try ItemEvent(itemId: item.id, kind: .deleted, detail: "undo").insert(db)
            }
            for change in result.changes {
                var restored = change.before
                restored.updatedAt = stamp  // newer than the change, so the backup takes it too
                try saveItem(restored, db)
                try ItemEvent(itemId: restored.id, kind: .edited, detail: "undo").insert(db)
            }
            for change in result.listChanges {
                if var restored = change.before {
                    restored.updatedAt = stamp
                    try Self.saveRecord(restored, db)
                } else {
                    var gone = change.after
                    gone.deletedAt = stamp
                    gone.updatedAt = stamp
                    try Self.saveRecord(gone, db)
                }
            }
            for list in result.newLists {
                var gone = list
                gone.deletedAt = stamp
                gone.updatedAt = stamp
                try Self.saveRecord(gone, db)
            }
            for memory in result.remembered {
                var gone = memory
                gone.deletedAt = stamp
                gone.updatedAt = stamp
                try Self.saveRecord(gone, db)
            }
            for memory in result.forgotten {
                var back = memory
                back.deletedAt = nil
                back.updatedAt = stamp
                try Self.saveRecord(back, db)
            }
            for change in result.habitChanges {
                try Self.setHabitCheck(change.habit, day: change.day, checked: !change.checked, at: stamp, db)
            }
            for edit in result.habitEdits {
                var back = edit.before ?? edit.after
                if edit.before == nil { back.deletedAt = stamp }
                back.updatedAt = stamp
                try Self.saveRecord(back, db)
            }
            for change in result.scheduleChanges {
                var back = change.before ?? change.after
                if change.before == nil { back.deletedAt = stamp }
                back.updatedAt = stamp
                try Self.saveRecord(back, db)
            }
        }
    }

    // MARK: - Picking times

    /// To-dos that should be on the schedule but have no clock time yet. Musts first.
    var needingTimes: [Item] {
        items.filter(Slotting.needsTime).sorted { a, b in
            if a.importance != b.importance { return a.importance == .must }
            let da = a.startAt ?? .distantFuture, db = b.startAt ?? .distantFuture
            if da != db { return da < db }
            return a.createdAt < b.createdAt
        }
    }

    /// The hours wait. puts to-dos in (mine, learned, or standard). See Rhythm.
    func dayHours(now: Date = Date()) -> Slotting.Window {
        Rhythm.hours(items: items, now: now, calendar: calendar).window
    }

    /// "Find times": a time for each of these, in my free time, without saving (shown first).
    func planTimes(_ picked: [Item], when: FindTimes.When, now: Date = Date()) -> [Item] {
        FindTimes.plan(picked, when: when, among: itemsWithWork(now: now, calendar: calendar),
                       hours: dayHours(now: now), now: now, calendar: calendar)
    }

    /// Saves a Find times plan. Returned so it can be shown and undone (`undoCapture`).
    @discardableResult
    func applyTimes(_ planned: [Item], now: Date = Date()) -> CaptureResult {
        let changes = planned.compactMap { after -> CaptureChange? in
            guard let before = items.first(where: { $0.id == after.id }) else { return nil }
            var stamped = after
            stamped.updatedAt = now
            return CaptureChange(kind: .rescheduled, before: before, after: stamped)
        }
        let result = CaptureResult(
            created: [], changes: changes, summary: nil, question: nil,
            pickedTimes: Set(changes.map(\.after.id)))
        applyCapture(result, detail: "picked a time")
        return result
    }

    // MARK: - Helpers

    private func mutate(_ item: Item, event: ItemEvent.Kind, _ change: (inout Item) -> Void) {
        var changed = item
        change(&changed)
        changed.updatedAt = Date()
        let saved = changed
        write { db in
            try saveItem(saved, db)
            try ItemEvent(itemId: saved.id, kind: event).insert(db)
        }
    }

    /// Saves a changed item and marks it for the next sync, then keeps a repeating
    /// series going (see ItemStore+Repeats). (New rows and new events are marked by
    /// the column default.)
    private func saveItem(_ item: Item, _ db: Database) throws {
        let before = try Item.fetchOne(db, key: item.id)
        try item.update(db)
        try db.execute(sql: "UPDATE item SET needsSync = 1 WHERE id = ?", arguments: [item.id])
        try Self.followRepeats(before: before, after: item, db, now: clock(), calendar: calendar)
        try Self.followDeadline(before: before, after: item, db, now: clock())
    }

    /// Runs changes in one transaction, then reloads and tells `onChange`.
    func write(_ updates: (Database) throws -> Void) {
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
