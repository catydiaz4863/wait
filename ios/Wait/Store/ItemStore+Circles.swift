import Foundation
import GRDB

/// My circles of friends (see FriendCircle). Private: they sync to my own backup only.
extension ItemStore {
    /// New or changed: saves it (and syncs it). An empty name becomes "My circle".
    func save(_ circle: FriendCircle) {
        var changed = circle
        changed.name = Self.nonEmpty(circle.name) ?? "My circle"
        changed.emoji = Self.nonEmpty(circle.emoji) ?? "🔒"
        var seen = Set<String>()
        changed.members = circle.members.filter { seen.insert($0).inserted }
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
        TipLog.markUsed(.circles)
    }

    func deleteCircle(_ circle: FriendCircle) {
        var gone = circle
        gone.deletedAt = Date()
        gone.updatedAt = Date()
        write { db in try Self.saveRecord(gone, db) }
    }

    /// Not my friend anymore (removed or blocked): out of every circle. Nobody is told.
    func removeFromCircles(_ friendId: String) {
        for circle in circles where circle.members.contains(friendId) {
            var changed = circle
            changed.members.removeAll { $0 == friendId }
            save(changed)
        }
    }
}
