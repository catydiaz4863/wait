import Foundation

extension CaptureMapper {
    static let askWhenQuestion = "When do you want me to remind you?"

    /// "Remind me to give Alex his earphones back", with no when: it matters (never
    /// Someday), and wait. asks when, even if the AI forgot to. Only "someday",
    /// "whenever" or "no rush" keeps it a maybe.
    static func askWhen(said text: String, result: inout CaptureResult) {
        let lower = text.lowercased()
        let asks = ["remind me", "don't forget", "dont forget", "don't let me forget", "dont let me forget",
                    "recuérdame", "recuerdame", "recordarme"]
        let relaxed = ["someday", "whenever", "no rush", "eventually", "algún día", "algun dia"]
        guard asks.contains(where: lower.contains), !relaxed.contains(where: lower.contains) else { return }

        var timeless = false
        for index in result.created.indices {
            let item = result.created[index]
            guard item.kind == .task, item.startAt == nil, item.dueAt == nil,
                  item.timePrecision == .none, item.repeatRule == nil else { continue }
            result.created[index].importance = .must
            timeless = true
        }
        if timeless && result.question == nil { result.question = askWhenQuestion }
    }
}
