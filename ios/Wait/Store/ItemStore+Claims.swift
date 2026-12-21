import Foundation
import GRDB

/// "I'll get it" / "I'm getting this" on shared lists (48.4, 48.10, 48.11).
extension ItemStore {
    /// Who's getting it, not counting deleted ones.
    func claims(on entry: ListEntry) -> [ListClaim] {
        claims.filter { $0.entryId == entry.id && $0.deletedAt == nil }
    }

    func isClaimedByMe(_ entry: ListEntry) -> Bool {
        claims(on: entry).contains { $0.by == personKey }
    }

    /// Mine on or off. A gift's person never gets the claim either.
    func toggleClaim(_ entry: ListEntry, now: Date = Date()) {
        let id = ListClaim.id(entryId: entry.id, by: personKey)
        let existing = claims.first { $0.id == id }
        var claim = existing
            ?? ListClaim(listId: entry.listId, entryId: entry.id, by: personKey, forAccount: entry.forAccount, now: now)
        // Mine and active → take it back; missing or taken back → mine again.
        let active = existing != nil && existing?.deletedAt == nil
        claim.deletedAt = active ? now : nil
        claim.forAccount = entry.forAccount
        claim.updatedAt = now
        write { db in try Self.saveRecord(claim, db) }
    }
}
