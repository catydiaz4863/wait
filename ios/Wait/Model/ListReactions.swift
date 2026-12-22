import Foundation
import GRDB

/// My rating of one thing on a shared list (54): its own row, so ten people rating at
/// once never overwrite each other. Rating id → value, like ListEntry.ratings[person].
struct ListRating: Identifiable, Equatable, Codable {
    var id: String
    var listId: String
    var entryId: String
    /// Whose rating (an account id).
    var by: String
    var scores: [String: Int]
    /// The thing is for this person (a gift): they never get it.
    var forAccount: String?
    var updatedAt: Date = Date()
    var deletedAt: Date?

    init(listId: String, entryId: String, by: String, scores: [String: Int], forAccount: String? = nil, now: Date = Date()) {
        id = Self.id(entryId: entryId, by: by)
        self.listId = listId
        self.entryId = entryId
        self.by = by
        self.scores = scores
        self.forAccount = forAccount
        updatedAt = now
    }

    /// "r-<account>-<entry>": the backend only takes ratings that start with my account.
    static func id(entryId: String, by: String) -> String { "r-\(by)-\(entryId)" }
}

/// Something said about one thing on a shared list (54.2). Only its writer changes it.
struct ListComment: Identifiable, Equatable, Codable {
    static let maxLength = 500

    var id: String
    var listId: String
    var entryId: String
    var by: String
    var text: String
    var forAccount: String?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    init(listId: String, entryId: String, by: String, text: String, forAccount: String? = nil, now: Date = Date()) {
        id = "m-\(by)-\(UUID().uuidString)"
        self.listId = listId
        self.entryId = entryId
        self.by = by
        self.text = String(text.prefix(Self.maxLength))
        self.forAccount = forAccount
        createdAt = now
        updatedAt = now
    }
}

extension ListRating: FetchableRecord, PersistableRecord {
    static let databaseTableName = "listRating"
}

extension ListComment: FetchableRecord, PersistableRecord {
    static let databaseTableName = "listComment"
}
