import Foundation
import GRDB

/// Keeping repeating things going. See Logic/Repeats.swift.
extension ItemStore {
    /// After an item is saved: finishing or skipping a repeating one makes the next
    /// (once); bringing it back (undo, reopen) takes that next one away again.
    /// Deleting it ends the series.
    static func followRepeats(before: Item?, after: Item, _ db: Database, now: Date, calendar: Calendar) throws {
        guard let before, before.repeatRule != nil || after.repeatRule != nil else { return }
        let wasOpen = before.status == .open || before.status == .waiting
        let isOpen = after.status == .open || after.status == .waiting
        let series = after.seriesId ?? after.id

        // The other open ones in this series (normally none, or the next one).
        let others = try Item
            .filter(Column("deletedAt") == nil)
            .filter([Item.Status.open.rawValue, Item.Status.waiting.rawValue].contains(Column("status")))
            .filter(Column("id") != after.id)
            .filter(Column("seriesId") == series || Column("id") == series)
            .fetchAll(db)

        if wasOpen, !isOpen, before.deletedAt == nil, after.deletedAt == nil, after.repeatRule != nil {
            guard others.isEmpty, let next = Repeats.next(after: after, now: now, calendar: calendar) else { return }
            try next.insert(db)
            try ItemEvent(itemId: next.id, kind: .created, detail: "repeat").insert(db)
        } else if !wasOpen, isOpen, after.deletedAt == nil {
            for other in others where (other.startAt ?? .distantPast) > (after.startAt ?? .distantPast) {
                var gone = other
                gone.deletedAt = now
                gone.nextCheckAt = nil
                gone.updatedAt = now
                try gone.update(db)
                try db.execute(sql: "UPDATE item SET needsSync = 1 WHERE id = ?", arguments: [gone.id])
                try ItemEvent(itemId: gone.id, kind: .deleted, detail: "undo").insert(db)
            }
        }
    }

    /// Items plus read-only copies of what repeats, for the calendar (about a year ahead),
    /// and `answers`: stand-ins for invites I haven't answered (see AnswerNeeded).
    func calendarItems(now: Date = Date(), calendar: Calendar = .current, answers: [Item] = []) -> [Item] {
        let end = calendar.date(byAdding: .day, value: 400, to: now) ?? now
        return items + Repeats.projections(items, through: end, calendar: calendar) + phoneEvents + answers
    }

    // MARK: - One date of a series

    /// Skip on any date: the real one is skipped as before (the next one comes);
    /// a later date is just off.
    func skip(_ item: Item, on date: Date) {
        if Repeats.isOwnDay(item, date, calendar: calendar) {
            drop(item)
        } else {
            update(Repeats.skipping(item, on: date, calendar: calendar))
        }
    }

    /// Delete › Only this one: that date is gone, the rest stay.
    func deleteOne(_ item: Item, on date: Date) {
        if !Repeats.isOwnDay(item, date, calendar: calendar) {
            update(Repeats.skipping(item, on: date, calendar: calendar))
        } else if let next = Repeats.movedPast(item, calendar: calendar) {
            update(next)
        } else {
            delete(item)
        }
    }

    /// Delete › This and all after: the series ends before `date`. From the real
    /// one's own day that's the whole series.
    func deleteFrom(_ item: Item, on date: Date) {
        if Repeats.isOwnDay(item, date, calendar: calendar) {
            delete(item)
        } else {
            update(Repeats.ending(item, before: date, calendar: calendar))
        }
    }

    /// Next day on a later date: that date moves to the day after, on its own.
    func moveToNextDay(_ item: Item, from date: Date) {
        guard let single = Repeats.dayAfter(item, from: date, now: clock(), calendar: calendar) else { return }
        update(Repeats.skipping(item, on: date, calendar: calendar))
        add(single)
    }

    /// "Bring Jan 7 back".
    func bringBack(_ item: Item, on date: Date) {
        update(Repeats.bringingBack(item, date, calendar: calendar))
    }

    /// "Keep it going": no end date.
    func keepGoing(_ item: Item) {
        guard var rule = item.repeatRule else { return }
        rule.until = nil
        var copy = item
        copy.repeatRule = rule
        update(copy)
    }

    /// The real item behind a calendar copy (or the item itself).
    func seriesItem(for item: Item) -> Item {
        guard Repeats.isProjection(item) else { return item }
        let id = Repeats.sourceId(of: item)
        return items.first { $0.id == id } ?? item
    }
}
