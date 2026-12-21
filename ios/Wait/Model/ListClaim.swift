import Foundation
import GRDB

/// "I'll get it" / "I'm getting this" on a shared list (48.4, 48.10, 48.11). Its own row,
/// so on a can-see-only list (a wish list) it never reaches the person who shared it:
/// the backend keeps it from them. One per person per thing.
struct ListClaim: Identifiable, Equatable, Codable {
    var id: String
    var listId: String
    var entryId: String
    /// Who's getting it (an account id).
    var by: String
    /// The thing is for this person: they never get the claim either.
    var forAccount: String?
    var updatedAt: Date = Date()
    var deletedAt: Date?

    init(listId: String, entryId: String, by: String, forAccount: String? = nil, now: Date = Date()) {
        id = Self.id(entryId: entryId, by: by)
        self.listId = listId
        self.entryId = entryId
        self.by = by
        self.forAccount = forAccount
        updatedAt = now
    }

    /// "c-<account>-<entry>": the backend only takes claims that start with my account.
    static func id(entryId: String, by: String) -> String { "c-\(by)-\(entryId)" }
}

extension ListClaim: FetchableRecord, PersistableRecord {
    static let databaseTableName = "listClaim"
}
