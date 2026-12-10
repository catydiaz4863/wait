import Foundation

extension CaptureMapper {
    static let askWhenQuestion = "When do you want me to remind you?"

    /// "Remind me to…", "don't let me forget…", "recuérdame…", unless it's said to be
    /// a someday thing ("whenever", "no rush").
    static func asksToBeReminded(_ text: String) -> Bool {
        let lower = text.lowercased()
        let asks = ["remind me", "don't forget", "dont forget", "don't let me forget", "dont let me forget",
                    "recuérdame", "recuerdame", "recordarme"]
        let relaxed = ["someday", "whenever", "no rush", "eventually", "algún día", "algun dia"]
        return asks.contains(where: lower.contains) && !relaxed.contains(where: lower.contains)
    }

    /// A to-do with no when at all: no day, time, deadline or repeat.
    static func needsWhen(_ item: Item) -> Bool {
        item.kind == .task && item.startAt == nil && item.dueAt == nil
            && item.timePrecision == .none && item.repeatRule == nil
    }
}
