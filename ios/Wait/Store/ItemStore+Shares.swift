import Foundation
import GRDB

/// Events and lists shared with friends. A shared event is a normal item with the same
/// id on every phone; its shared fields (what, when, where, note) follow whoever changed
/// them last, and the rest (done, reminders) stays mine. A shared list and its entries
/// are fully shared. See Share and backend/src/shares.ts.
extension ItemStore {
    // MARK: Reading

    func share(for id: String) -> Share? {
        shares.first { $0.id == id }
    }

    /// Invites waiting for an answer, newest first.
    var invites: [Share] {
        shares.filter { $0.isInvited && ($0.event != nil || $0.listName != nil) }
    }

    /// Shared with at least one other person (going or asked).
    func isShared(_ id: String) -> Bool {
        guard let share = share(for: id) else { return false }
        return share.isGoing && !share.others.isEmpty
    }

    // MARK: Changes from here

    /// Just shared from this phone: remembered right away, so its changes go to the
    /// people on it, not to my backup. The next sync fills in the rest.
    func sharedFromHere(_ share: Share) {
        write { db in try share.save(db) }
    }

    /// Updates what I know about a share (an invite sent, nudges set) without a full sync.
    func updateShare(_ share: Share) {
        write { db in try share.save(db) }
    }

    // MARK: Changes from the backend

    /// Takes in what the backend sent about shared things. Groups first (who's on what,
    /// my answer), then the rows: the event's shared fields, a list and its entries.
    func applyShares(groups: [SyncWire.RemoteGroup], rows: [SyncWire.RemoteShareRow]) {
        guard !groups.isEmpty || !rows.isEmpty else { return }
        do {
            try database.dbQueue.write { db in
                for group in groups {
                    try Self.apply(group, db)
                }
                for row in rows {
                    try Self.apply(row, db, now: clock())
                }
            }
        } catch {
            print("wait.: failed to apply shared changes: \(error)")
        }
        reload()
        onChange?(items)
    }

    private static func apply(_ group: SyncWire.RemoteGroup, _ db: Database) throws {
        guard let kind = Share.Kind(rawValue: group.kind) else { return }
        // Cancelled, or I said no: it leaves this phone (it stays on theirs).
        if group.cancelled || group.myStatus == "declined" {
            try removeLocalCopy(id: group.id, kind: kind, db)
            try Share.deleteOne(db, key: group.id)
            return
        }
        var share = try Share.fetchOne(db, key: group.id) ?? Share(
            id: group.id, kind: kind, createdBy: group.createdBy, myStatus: group.myStatus,
            members: [], nudgesForMe: [], myNudges: [], event: nil, listName: nil)
        share.createdBy = group.createdBy
        share.myStatus = group.myStatus
        share.members = group.members
        share.nudgesForMe = group.nudgesForMe
        share.myNudges = group.myNudges
        try share.save(db)
    }

    private static func apply(_ row: SyncWire.RemoteShareRow, _ db: Database, now: Date) throws {
        guard var share = try Share.fetchOne(db, key: row.groupId) else { return }
        let going = share.isGoing

        if let event = row.event {
            share.event = event
            try share.save(db)
            guard going else { return }
            if row.deleted {
                try removeLocalCopy(id: share.id, kind: .event, db)
                try Share.deleteOne(db, key: share.id)
                return
            }
            if var local = try Item.fetchOne(db, key: event.id) {
                guard event.updatedAt.timeIntervalSince(local.updatedAt) > 0.0005 else { return }
                event.apply(to: &local)
                local.deletedAt = nil
                try local.update(db)
            } else {
                try event.newItem.insert(db)
                try ItemEvent(itemId: event.id, kind: .created, detail: "shared").insert(db)
            }
            try db.execute(sql: "UPDATE item SET needsSync = 0 WHERE id = ?", arguments: [event.id])
        } else if let list = row.list {
            share.listName = list.name
            try share.save(db)
            guard going else { return }
            if row.deleted {
                try removeLocalCopy(id: share.id, kind: .list, db)
                try Share.deleteOne(db, key: share.id)
                return
            }
            if var local = try ItemList.fetchOne(db, key: list.id) {
                guard list.updatedAt.timeIntervalSince(local.updatedAt) > 0.0005 else { return }
                list.apply(to: &local)
                local.deletedAt = nil
                try local.update(db)
            } else {
                try list.newList.insert(db)
            }
            try db.execute(sql: "UPDATE itemList SET needsSync = 0 WHERE id = ?", arguments: [list.id])
        } else if let entry = row.entry, going {
            let localUpdated = try Date.fetchOne(
                db, sql: "SELECT updatedAt FROM listEntry WHERE id = ?", arguments: [entry.id])
            if let localUpdated, entry.updatedAt.timeIntervalSince(localUpdated) <= 0.0005 { return }
            try entry.save(db)
            try db.execute(sql: "UPDATE listEntry SET needsSync = 0 WHERE id = ?", arguments: [entry.id])
        }
    }

    /// Hides my copy without sending anything: the change came from the backend.
    private static func removeLocalCopy(id: String, kind: Share.Kind, _ db: Database) throws {
        let stamp = Date()
        switch kind {
        case .event:
            try db.execute(
                sql: "UPDATE item SET deletedAt = ?, nextCheckAt = NULL, needsSync = 0 WHERE id = ? AND deletedAt IS NULL",
                arguments: [stamp, id])
        case .list:
            try db.execute(
                sql: "UPDATE itemList SET deletedAt = ?, needsSync = 0 WHERE id = ? AND deletedAt IS NULL",
                arguments: [stamp, id])
            try db.execute(
                sql: "UPDATE listEntry SET deletedAt = ?, needsSync = 0 WHERE listId = ? AND deletedAt IS NULL",
                arguments: [stamp, id])
        }
    }
}
