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

        var lists: [ItemList] { records?.compactMap(\.list) ?? [] }
        var entries: [ListEntry] { records?.compactMap(\.entry) ?? [] }
        var memories: [Memory] { records?.compactMap(\.memory) ?? [] }
        var habits: [Habit] { records?.compactMap(\.habit) ?? [] }
        var habitChecks: [HabitCheck] { records?.compactMap(\.habitCheck) ?? [] }
        var schedules: [Schedule] { records?.compactMap(\.schedule) ?? [] }
    }

    static func request(since: Int, pending: PendingChanges) -> Request {
        Request(
            since: since,
            items: pending.items.map { item in
                ItemPush(
                    id: item.id,
                    updatedAt: Self.string(from: item.updatedAt),
                    deletedAt: item.deletedAt.map { Self.string(from: $0) },
                    item: item)
            },
            events: pending.events.map { EventPush(id: $0.id, itemId: $0.itemId, event: $0) },
            records: pending.lists.map { list in
                RecordPush(kind: "list", id: list.id, updatedAt: list.updatedAt, deletedAt: list.deletedAt, data: list)
            } + pending.entries.map { entry in
                RecordPush(kind: "listEntry", id: entry.id, updatedAt: entry.updatedAt, deletedAt: entry.deletedAt, data: entry)
            } + pending.memories.map { memory in
                RecordPush(kind: "memory", id: memory.id, updatedAt: memory.updatedAt, deletedAt: memory.deletedAt, data: memory)
            } + pending.habits.map { habit in
                RecordPush(kind: "habit", id: habit.id, updatedAt: habit.updatedAt, deletedAt: habit.deletedAt, data: habit)
            } + pending.habitChecks.map { check in
                RecordPush(kind: "habitCheck", id: check.id, updatedAt: check.updatedAt, deletedAt: check.deletedAt, data: check)
            } + pending.schedules.map { schedule in
                RecordPush(kind: "schedule", id: schedule.id, updatedAt: schedule.updatedAt, deletedAt: schedule.deletedAt, data: schedule)
            })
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
