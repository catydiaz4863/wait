import Foundation

/// Where a tap on a friend's notification goes (N1): the exact thing it's about.
/// Challenges, shared plans and "wants to see your schedule" have their own routes in
/// NotificationManager; this covers the rest (lists, shared events, to-dos, requests).
enum PushRoute: Equatable {
    /// A shared list: its page.
    case list(String)
    /// A shared event or a to-do a friend sent, already on my phone: its page.
    case item(String)
    /// A friend's page ("Angel accepted your friend request").
    case friend(String)
    /// Something waiting on my answer that isn't on my phone yet (a request, an invite,
    /// an ask): the inbox, where I answer it.
    case inbox

    /// - Parameters:
    ///   - groupId: a shared list or event (its id is the list's or event's own id).
    ///   - askId: a to-do a friend sent (its id is the to-do's id on my phone).
    ///   - fromId: who it's from.
    ///   - lists, items: what's on my phone now. friends: who I'm friends with now.
    static func route(
        groupId: String?, askId: String?, fromId: String?,
        lists: Set<String>, items: Set<String>, friends: Set<String>
    ) -> PushRoute {
        if let groupId {
            if lists.contains(groupId) { return .list(groupId) }
            if items.contains(groupId) { return .item(groupId) }
            return .inbox  // an invite I haven't answered
        }
        if let askId {
            return items.contains(askId) ? .item(askId) : .inbox  // "ask first": answered in the inbox
        }
        // Only who it's from: a request waits in the inbox; a new friend opens their page.
        if let fromId, friends.contains(fromId) { return .friend(fromId) }
        return .inbox
    }
}
