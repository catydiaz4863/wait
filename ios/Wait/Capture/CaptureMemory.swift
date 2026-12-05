import Foundation

/// The memory side of a capture: what wait. knows goes up with short refs ("m3"),
/// new facts and forgets come back. Pure, unit-tested.

struct KnownMemory: Encodable, Equatable {
    var ref: String
    var text: String
    var category: String
}

struct MemoryContext {
    var memories: [String: Memory] = [:]
    var wire: [KnownMemory] = []

    static let maxMemories = 80

    /// Newest first when there are too many: recent things matter most.
    static func build(_ memories: [Memory]) -> MemoryContext {
        var context = MemoryContext()
        let chosen = memories.filter { $0.deletedAt == nil }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(maxMemories)
        for (index, memory) in chosen.enumerated() {
            let ref = "m\(index + 1)"
            context.memories[ref] = memory
            context.wire.append(KnownMemory(ref: ref, text: memory.text, category: memory.category.rawValue))
        }
        return context
    }
}

/// A new fact from the backend.
struct RememberWire: Decodable, Equatable {
    var text: String
    var category: String = "other"

    enum CodingKeys: String, CodingKey { case text, category }

    init(text: String, category: String = "other") {
        self.text = text
        self.category = category
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "other"
    }
}

extension CaptureMapper {
    /// What to remember and forget. With learning off, nothing new is saved
    /// (forgetting still works: that's me asking).
    static func memoryChanges(
        remember: [RememberWire], forget: [String], context: MemoryContext, learns: Bool, now: Date
    ) -> (remembered: [Memory], forgotten: [Memory]) {
        var forgotten: [Memory] = []
        for ref in forget {
            guard let memory = context.memories[ref], !forgotten.contains(where: { $0.id == memory.id }) else { continue }
            forgotten.append(memory)
        }
        guard learns else { return ([], forgotten) }
        let gone = Set(forgotten.map(\.id))
        var known = Set(context.memories.values.filter { !gone.contains($0.id) }.map { $0.text.lowercased() })
        var remembered: [Memory] = []
        for wire in remember {
            let text = wire.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, known.insert(text.lowercased()).inserted else { continue }
            remembered.append(Memory(
                text: text, category: Memory.Category(rawValue: wire.category) ?? .other, source: .chat,
                createdAt: now, updatedAt: now))
        }
        return (remembered, forgotten)
    }
}
