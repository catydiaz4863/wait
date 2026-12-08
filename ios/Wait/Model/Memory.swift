import Foundation
import GRDB

/// Something wait. knows about me: "Maya is my sister", "Works 9-5 on weekdays",
/// "Hates mornings". Learned from the chat or added by me; I can read, fix and
/// delete all of it in Settings. Sent to Claude as context. See docs/PRD.md.
struct Memory: Identifiable, Equatable, Codable {
    enum Category: String, Codable, CaseIterable {
        /// Work hours, sleep, gym days, how long things take me.
        case routine
        /// Who's who: "Maya is my sister".
        case people
        /// Food, places, likes and dislikes.
        case likes
        /// Anything else.
        case other

        var title: String {
            switch self {
            case .routine: return "Your routine"
            case .people: return "People"
            case .likes: return "Likes & dislikes"
            case .other: return "Other"
            }
        }

        var symbol: String {
            switch self {
            case .routine: return "clock"
            case .people: return "person.2"
            case .likes: return "heart"
            case .other: return "sparkles"
            }
        }
    }

    enum Source: String, Codable {
        /// The chat picked it up.
        case chat
        /// I typed it in Settings.
        case me
    }

    var id: String = UUID().uuidString
    var text: String
    var category: Category = .other
    var source: Source = .chat
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
}

// Like items, the sync flag lives in a `needsSync` column only.
extension Memory: FetchableRecord, PersistableRecord {
    static let databaseTableName = "memory"
}
