import Foundation
import GRDB

/// My own group of friends ("🏀 The crew"), to invite them in one tap (mock 35.2–35.4).
/// Only I see it: nobody is told they're in one, or that circles exist. Synced to my
/// own backup like schedules, so it comes back on a new phone. Never shared.
struct FriendCircle: Identifiable, Equatable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var emoji: String = "⭕️"
    /// Friend ids. Someone who isn't my friend anymore is skipped (see `friends(in:)`).
    var members: [String] = []
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    /// The emoji row on "New circle".
    static let emojis = ["⭕️", "🏡", "💼", "⚽️", "🎮", "🎓", "🍻", "✨"]

    /// Members who are still my friends, in circle order.
    func friendIds(among friends: Set<String>) -> [String] {
        members.filter { friends.contains($0) }
    }
}

// Like schedules, the sync flag lives in a `needsSync` column only.
extension FriendCircle: FetchableRecord, PersistableRecord {
    static let databaseTableName = "friendCircle"
}
