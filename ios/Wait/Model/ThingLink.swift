import Foundation
import GRDB

/// Two things that go together (Linked): a to-do for a plan, a list on a trip, a spot
/// picked from a list, a habit a plan counts for. It shows on both sides. Removing a
/// link never deletes either thing.
///
/// `from` is what was added (the to-do, the list), `to` is what it was added to (the
/// plan). A to-do or plan is for one thing at most; lists and habits can go on many.
/// The id is built from both ends, so linking the same two again brings the same record
/// back, and two phones linking them make one. See Logic/Links.swift.
struct ThingLink: Identifiable, Equatable, Codable {
    enum Kind: String, Codable, CaseIterable {
        /// A plan or to-do (an Item).
        case item
        case list
        /// One thing on a list ("Snooze" on Brunch spots to try).
        case entry
        case habit
    }

    /// One side of a link.
    struct End: Hashable, Codable {
        var kind: Kind
        var id: String

        static func item(_ id: String) -> End { End(kind: .item, id: id) }
        static func list(_ id: String) -> End { End(kind: .list, id: id) }
        static func entry(_ id: String) -> End { End(kind: .entry, id: id) }
        static func habit(_ id: String) -> End { End(kind: .habit, id: id) }
    }

    var id: String
    var fromKind: Kind
    var fromId: String
    var toKind: Kind
    var toId: String
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    init(from: End, to: End, now: Date = Date()) {
        self.id = Self.id(from: from, to: to)
        self.fromKind = from.kind
        self.fromId = from.id
        self.toKind = to.kind
        self.toId = to.id
        self.createdAt = now
        self.updatedAt = now
    }

    static func id(from: End, to: End) -> String {
        "\(from.kind.rawValue):\(from.id)>\(to.kind.rawValue):\(to.id)"
    }

    var from: End { End(kind: fromKind, id: fromId) }
    var to: End { End(kind: toKind, id: toId) }
    var isLive: Bool { deletedAt == nil }

    func touches(_ end: End) -> Bool { from == end || to == end }

    /// The other side, seen from `end`; nil if this link isn't on it.
    func other(than end: End) -> End? {
        if from == end { return to }
        if to == end { return from }
        return nil
    }
}

// Like items, the sync flag lives in a `needsSync` column only.
extension ThingLink: FetchableRecord, PersistableRecord {
    static let databaseTableName = "thingLink"
}
