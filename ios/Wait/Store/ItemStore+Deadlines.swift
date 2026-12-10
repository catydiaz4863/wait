import Foundation
import GRDB

/// Deadlines and their work sessions. See Logic/Deadlines.swift.
extension ItemStore {
    /// Books work sessions for a deadline (replacing ones still open and ahead).
    /// Returns what it booked; empty when there's no room or no due date.
    @discardableResult
    func planSessions(for deadline: Item, count: Int, minutes: Int = Deadlines.defaultMinutes,
                      now: Date = Date(), calendar: Calendar = .current) -> [Item] {
        let stale = items.filter {
            $0.sessionFor == deadline.id && $0.status == .open && ($0.startAt ?? now) >= now
        }
        let schedule = itemsWithWork(now: now, calendar: calendar).filter { item in !stale.contains { $0.id == item.id } }
        let booked = Deadlines.sessions(
            for: deadline, count: count, minutes: minutes, among: schedule,
            hours: dayHours(now: now), now: now, calendar: calendar)
        if !stale.isEmpty { delete(stale) }
        add(booked, detail: "sessions")
        return booked
    }

    /// The work sessions booked for a deadline, soonest first.
    func sessions(for deadline: Item) -> [Item] {
        items.filter { $0.sessionFor == deadline.id && $0.status != .dropped }
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
    }

    /// When a deadline is finished, dropped or deleted, the sessions still open for it go
    /// too (no more "Work on: …" for something that's done). Runs inside the save.
    /// When the due date moves earlier (or goes away), sessions now after it go too.
    static func followDeadline(before: Item?, after: Item, _ db: Database, now: Date) throws {
        guard after.sessionFor == nil else { return }
        let closed = after.status == .done || after.status == .dropped || after.deletedAt != nil
        let wasOpen = before.map { $0.status == .open || $0.status == .waiting } ?? true
        let dueMoved = before != nil && before?.dueAt != nil && before?.dueAt != after.dueAt
        guard (closed && (wasOpen || after.deletedAt != nil)) || dueMoved else { return }
        let open = try Item
            .filter(Column("sessionFor") == after.id && Column("status") == Item.Status.open.rawValue
                && Column("deletedAt") == nil)
            .fetchAll(db)
            .filter { session in
                if closed { return true }
                // Still open, due date changed: only what no longer fits before it.
                guard let due = after.dueAt else { return (session.startAt ?? now) >= now }
                return (session.endAt ?? session.startAt ?? now) > due
            }
        for var session in open {
            session.status = .dropped
            session.nextCheckAt = nil
            session.updatedAt = now
            try session.update(db)
            try db.execute(sql: "UPDATE item SET needsSync = 1 WHERE id = ?", arguments: [session.id])
            try ItemEvent(itemId: session.id, kind: .dropped,
                          detail: closed ? "deadline closed" : "deadline moved").insert(db)
        }
    }
}
