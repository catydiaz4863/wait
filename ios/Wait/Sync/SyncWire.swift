import Foundation

/// What goes over the wire to the backend (backend/src/index.ts).
/// Dates are ISO 8601 UTC with milliseconds, e.g. 2026-12-09T15:00:00.000Z:
/// fixed width, so the server can compare them as text.
enum SyncWire {
    struct Request: Encodable {
        let since: Int
        let items: [ItemPush]
        let events: [EventPush]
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
            events: pending.events.map { EventPush(id: $0.id, itemId: $0.itemId, event: $0) })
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
