import Foundation
import Observation

/// "🗑 Deleted Recipes · Undo" (bug fix): deleting my own list doesn't ask, it goes right
/// away with Undo for a few seconds on Lists, whether it was deleted there or from inside it.
@MainActor @Observable
final class ListUndo {
    static let shared = ListUndo()

    struct Pending: Equatable {
        let id = UUID()
        let text: String
        /// List id → when it was deleted, to bring it and its things back.
        let deleted: [String: Date]
    }

    var pending: Pending?
}
