import Foundation

/// What goes over the wire to the backend (backend/src/index.ts).
/// Dates are ISO 8601 UTC with milliseconds, e.g. 2026-12-09T15:00:00.000Z:
/// fixed width, so the server can compare them as text.
enum SyncWire {
    struct Request: Encodable {
        let since: Int
        let items: [ItemPush]
        let events: [EventPush]
        let records: [RecordPush]
        /// Changes to events and lists shared with friends (backend/src/shares.ts).
        let shares: [SharePush]
    }

    /// A change to something shared: the event's shared fields, a list, or an entry.
    struct SharePush: Encodable {
        let kind: String
        let id: String
        let groupId: String
        let updatedAt: String
        let deletedAt: String?
        let data: any Encodable
        /// Told to the others: "Now Sat, Dec 13 · 6:00 PM (was 5:00 PM)".
        let announce: String?

        private enum CodingKeys: String, CodingKey { case kind, id, groupId, updatedAt, deletedAt, data, announce }

        init(kind: String, id: String, groupId: String, updatedAt: Date, deletedAt: Date?, data: any Encodable,
             announce: String? = nil) {
            self.kind = kind
            self.id = id
            self.groupId = groupId
            self.updatedAt = SyncWire.string(from: updatedAt)
            self.deletedAt = deletedAt.map { SyncWire.string(from: $0) }
            self.data = data
            self.announce = announce
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(kind, forKey: .kind)
            try c.encode(id, forKey: .id)
            try c.encode(groupId, forKey: .groupId)
            try c.encode(updatedAt, forKey: .updatedAt)
            try c.encode(deletedAt, forKey: .deletedAt)
            try c.encode(data, forKey: .data)
            try c.encodeIfPresent(announce, forKey: .announce)
        }

        static func event(_ item: Item, known: SharedEvent?) -> SharePush {
            let shared = SharedEvent(item)
            let announce = item.deletedAt == nil ? known.flatMap { shared.change(from: $0) } : nil
            return SharePush(kind: "event", id: item.id, groupId: item.id, updatedAt: item.updatedAt,
                             deletedAt: item.deletedAt, data: shared, announce: announce)
        }

        static func list(_ list: ItemList) -> SharePush {
            SharePush(kind: "list", id: list.id, groupId: list.id, updatedAt: list.updatedAt,
                      deletedAt: list.deletedAt, data: SharedList(list))
        }

        static func claim(_ claim: ListClaim) -> SharePush {
            SharePush(kind: "claim", id: claim.id, groupId: claim.listId, updatedAt: claim.updatedAt,
                      deletedAt: claim.deletedAt, data: ClaimData(claim))
        }

        static func rating(_ rating: ListRating) -> SharePush {
            SharePush(kind: "rating", id: rating.id, groupId: rating.listId, updatedAt: rating.updatedAt,
                      deletedAt: rating.deletedAt, data: RatingData(rating))
        }

        static func comment(_ comment: ListComment) -> SharePush {
            SharePush(kind: "comment", id: comment.id, groupId: comment.listId, updatedAt: comment.updatedAt,
                      deletedAt: comment.deletedAt, data: CommentData(comment))
        }

        static func entry(_ entry: ListEntry) -> SharePush {
            SharePush(kind: "listEntry", id: entry.id, groupId: entry.listId, updatedAt: entry.updatedAt,
                      deletedAt: entry.deletedAt, data: entry)
        }
    }

    /// What's new with shared things: who's on them, and the rows I can see.
    struct SharesPull: Decodable {
        let groups: [RemoteGroup]
        let rows: [RemoteShareRow]
    }

    struct RemoteGroup: Decodable {
        let id: String
        let kind: String
        let createdBy: String
        let cancelled: Bool
        /// Lists only the person who shared it changes. Missing from an older backend.
        var viewOnly: Bool? = nil
        let myStatus: String
        let members: [Share.Member]
        let nudgesForMe: [Share.NudgeForMe]
        let myNudges: [Share.MyNudge]
    }

    /// A shared row. Kinds this version doesn't know are skipped.
    struct RemoteShareRow: Decodable {
        let id: String
        let groupId: String
        let deleted: Bool
        let event: SharedEvent?
        let list: SharedList?
        let entry: ListEntry?
        let claim: ClaimData?
        let rating: RatingData?
        let comment: CommentData?

        private enum CodingKeys: String, CodingKey { case kind, id, groupId, deleted, data }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decode(String.self, forKey: .kind)
            id = try c.decode(String.self, forKey: .id)
            groupId = try c.decode(String.self, forKey: .groupId)
            deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
            event = kind == "event" ? try? c.decode(SharedEvent.self, forKey: .data) : nil
            list = kind == "list" ? try? c.decode(SharedList.self, forKey: .data) : nil
            entry = kind == "listEntry" ? try? c.decode(ListEntry.self, forKey: .data) : nil
            claim = kind == "claim" ? try? c.decode(ClaimData.self, forKey: .data) : nil
            rating = kind == "rating" ? try? c.decode(RatingData.self, forKey: .data) : nil
            comment = kind == "comment" ? try? c.decode(CommentData.self, forKey: .data) : nil
        }
    }

    /// My rating, as it travels (54): the backend checks `by` is whoever sent it.
    struct RatingData: Codable, Equatable {
        let entryId: String
        let by: String
        let values: [String: Int]
        let forAccount: String?

        init(_ rating: ListRating) {
            entryId = rating.entryId
            by = rating.by
            values = rating.scores
            forAccount = rating.forAccount
        }
    }

    /// A comment, as it travels (54.2).
    struct CommentData: Codable, Equatable {
        let entryId: String
        let by: String
        let text: String
        let createdAt: Date?
        let forAccount: String?

        init(_ comment: ListComment) {
            entryId = comment.entryId
            by = comment.by
            text = comment.text
            createdAt = comment.createdAt
            forAccount = comment.forAccount
        }
    }

    /// "I'm getting this", as it travels: the backend checks `by` is whoever sent it.
    struct ClaimData: Codable, Equatable {
        let entryId: String
        let by: String
        let forAccount: String?

        init(_ claim: ListClaim) {
            entryId = claim.entryId
            by = claim.by
            forAccount = claim.forAccount
        }
    }

    /// A list, list entry, memory, habit or habit check, as the backend's generic `record`.
    struct RecordPush: Encodable {
        let kind: String
        let id: String
        let updatedAt: String
        let deletedAt: String?
        let data: any Encodable

        private enum CodingKeys: String, CodingKey { case kind, id, updatedAt, deletedAt, data }

        init(kind: String, id: String, updatedAt: Date, deletedAt: Date?, data: any Encodable) {
            self.kind = kind
            self.id = id
            self.updatedAt = SyncWire.string(from: updatedAt)
            self.deletedAt = deletedAt.map { SyncWire.string(from: $0) }
            self.data = data
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(kind, forKey: .kind)
            try c.encode(id, forKey: .id)
            try c.encode(updatedAt, forKey: .updatedAt)
            try c.encode(deletedAt, forKey: .deletedAt)
            try c.encode(data, forKey: .data)
        }
    }

    /// A record from the backend. Kinds this version doesn't know are skipped.
    struct RemoteRecord: Decodable {
        let list: ItemList?
        let entry: ListEntry?
        let memory: Memory?
        let habit: Habit?
        let habitCheck: HabitCheck?
        let schedule: Schedule?
        let circle: FriendCircle?
        let link: ThingLink?

        private enum CodingKeys: String, CodingKey { case kind, data }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decode(String.self, forKey: .kind)
            list = kind == "list" ? try? c.decode(ItemList.self, forKey: .data) : nil
            entry = kind == "listEntry" ? try? c.decode(ListEntry.self, forKey: .data) : nil
            memory = kind == "memory" ? try? c.decode(Memory.self, forKey: .data) : nil
            habit = kind == "habit" ? try? c.decode(Habit.self, forKey: .data) : nil
            habitCheck = kind == "habitCheck" ? try? c.decode(HabitCheck.self, forKey: .data) : nil
            schedule = kind == "schedule" ? try? c.decode(Schedule.self, forKey: .data) : nil
            circle = kind == "circle" ? try? c.decode(FriendCircle.self, forKey: .data) : nil
            link = kind == "link" ? try? c.decode(ThingLink.self, forKey: .data) : nil
        }
    }

    struct ItemPush: Encodable {
        let id: String
        let updatedAt: String
        let deletedAt: String?
        let item: Item
    }

    struct EventPush: Encodable {
        let id: String
        let itemId: String
        let event: ItemEvent
    }

    struct Response: Decodable {
        let cursor: Int
        let items: [Item]
        let events: [ItemEvent]
        /// Missing from a backend older than lists.
        let records: [RemoteRecord]?
        /// Missing from a backend older than friends.
        let shares: SharesPull?

        var lists: [ItemList] { records?.compactMap(\.list) ?? [] }
        var entries: [ListEntry] { records?.compactMap(\.entry) ?? [] }
        var memories: [Memory] { records?.compactMap(\.memory) ?? [] }
        var habits: [Habit] { records?.compactMap(\.habit) ?? [] }
        var habitChecks: [HabitCheck] { records?.compactMap(\.habitCheck) ?? [] }
        var schedules: [Schedule] { records?.compactMap(\.schedule) ?? [] }
        var circles: [FriendCircle] { records?.compactMap(\.circle) ?? [] }
        var links: [ThingLink] { records?.compactMap(\.link) ?? [] }
    }

    static func request(since: Int, pending: PendingChanges) -> Request {
        // Built step by step: one long `+` chain is slow for the compiler.
        var records: [RecordPush] = []
        records += pending.lists.map { RecordPush(kind: "list", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0) }
        records += pending.entries.map {
            RecordPush(kind: "listEntry", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0)
        }
        records += pending.memories.map {
            RecordPush(kind: "memory", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0)
        }
        records += pending.habits.map { RecordPush(kind: "habit", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0) }
        records += pending.habitChecks.map {
            RecordPush(kind: "habitCheck", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0)
        }
        records += pending.schedules.map {
            RecordPush(kind: "schedule", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0)
        }
        records += pending.circles.map {
            RecordPush(kind: "circle", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0)
        }
        records += pending.links.map {
            RecordPush(kind: "link", id: $0.id, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt, data: $0)
        }
        var shares: [SharePush] = pending.sharedItems.map { SharePush.event($0, known: pending.knownEvents[$0.id]) }
        shares += pending.sharedLists.map { SharePush.list($0) }
        shares += pending.sharedEntries.map { SharePush.entry($0) }
        shares += pending.sharedClaims.map { SharePush.claim($0) }
        shares += pending.sharedRatings.map { SharePush.rating($0) }
        shares += pending.sharedComments.map { SharePush.comment($0) }
        return Request(
            since: since,
            items: pending.items.map { item in
                ItemPush(
                    id: item.id,
                    updatedAt: Self.string(from: item.updatedAt),
                    deletedAt: item.deletedAt.map { Self.string(from: $0) },
                    item: item)
            },
            events: pending.events.map { EventPush(id: $0.id, itemId: $0.itemId, event: $0) },
            records: records,
            shares: shares)
    }

    // MARK: - Dates

    static func string(from date: Date) -> String {
        withFractional.string(from: date)
    }

    static func date(from string: String) -> Date? {
        withFractional.date(from: string) ?? plain.date(from: string)
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.string(from: date))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let parsed = Self.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(text)")
            }
            return parsed
        }
        return decoder
    }

    // ISO8601DateFormatter is thread-safe.
    private static let withFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plain = ISO8601DateFormatter()
}
