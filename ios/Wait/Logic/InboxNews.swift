import Foundation

/// News in the inbox: a friend answered my plan, or did (or passed on) what I asked.
/// Nothing to do, so no buttons and no red number. Each shows for 2 days from when
/// this phone first saw it, then clears itself. Worked out from what's already synced;
/// only the "first seen" times are kept, on this phone.
struct InboxNews: Identifiable, Equatable {
    let id: String
    let personId: String
    let name: String
    let emoji: String
    /// "is in for", "can't make", "joined", "passed on", "did"
    let verb: String
    let title: String
    /// A challenge it's about: tapping the news opens it.
    var challengeId: String? = nil
    var when: Date = .distantPast

    /// "👍 Angel is in for Secret Santa"
    var sentence: String { "\(emoji) \(name) \(verb) \(title)" }
}

extension Inbox {
    static let newsKey = "inboxNews"
    static let newsDays: Double = 2
    /// Enough to remember; the oldest are forgotten first.
    static let newsKept = 400

    /// Everything a friend has answered, as news. Not yet filtered by how new it is.
    static func newsCandidates(shares: [Share], asksFromMe: [FriendAsk], challenges: [Challenge] = [],
                               me: String? = nil) -> [InboxNews] {
        var out: [InboxNews] = []
        // Plans I'm on: someone else said yes or no. Not the person who made it (they're in).
        for share in shares where share.isGoing {
            let title = share.event?.title ?? share.listName ?? "your plan"
            for member in share.others where member.id != share.createdBy {
                let isList = share.kind == .list
                let said: (String, String)?
                switch member.status {
                case "going": said = ("👍", isList ? "joined" : "is in for")
                case "declined": said = ("👋", isList ? "passed on" : "can't make")
                case "maybe": said = ("🤔", "might come to")
                default: said = nil
                }
                guard let said else { continue }
                out.append(InboxNews(id: "plan:\(share.id):\(member.id):\(member.status)", personId: member.id,
                                     name: member.displayName, emoji: said.0, verb: said.1, title: title))
            }
        }
        // What I asked a friend to do.
        for ask in asksFromMe {
            let said: (String, String)?
            switch ask.state {
            case .added: said = ("👍", "accepted")
            case .done: said = ("✅", "did")
            case .declined: said = ("🙅", "said no to")
            case .removed: said = ("🚫", "accepted, then dropped")
            default: said = nil
            }
            guard let said else { continue }
            out.append(InboxNews(id: "ask:\(ask.id):\(ask.state.rawValue)", personId: ask.person,
                                 name: ask.name, emoji: said.0, verb: said.1, title: ask.title))
        }
        // Challenges I'm in: a friend said yes. Not me, and not the host (they made it).
        for challenge in challenges where challenge.state != .cancelled && challenge.status(of: me) == .in {
            for person in challenge.joined where person.id != me && person.id != challenge.host {
                out.append(InboxNews(id: "challenge:\(challenge.id):\(person.id):in", personId: person.id,
                                     name: person.name, emoji: "🏆", verb: "is in for",
                                     title: challenge.title, challengeId: challenge.id))
            }
        }
        return out
    }

    /// The news from the last 2 days, newest first. The first time there's anything,
    /// what's already there counts as old, so updating the app doesn't flood the inbox.
    static func news(_ candidates: [InboxNews], now: Date, _ defaults: UserDefaults = .standard) -> [InboxNews] {
        let stored = defaults.dictionary(forKey: newsKey) as? [String: Double]
        guard stored != nil || !candidates.isEmpty else { return [] }
        var seen = stored ?? [:]
        let firstTime = stored == nil
        var changed = firstTime
        for news in candidates where seen[news.id] == nil {
            seen[news.id] = firstTime ? 0 : now.timeIntervalSince1970
            changed = true
        }
        if seen.count > newsKept {
            for (id, _) in seen.sorted(by: { $0.value < $1.value }).prefix(seen.count - newsKept) { seen[id] = nil }
            changed = true
        }
        if changed { defaults.set(seen, forKey: newsKey) }

        let cutoff = now.addingTimeInterval(-newsDays * 86_400)
        var seenIds = Set<String>()
        return candidates
            .filter { seenIds.insert($0.id).inserted }
            .compactMap { news -> InboxNews? in
                guard let at = seen[news.id], at > 0 else { return nil }
                var news = news
                news.when = Date(timeIntervalSince1970: at)
                return news.when > cutoff ? news : nil
            }
            .sorted { $0.when != $1.when ? $0.when > $1.when : $0.id < $1.id }
    }

    /// Swiped away: gone now, as if it were old.
    static func clearNews(_ id: String, _ defaults: UserDefaults = .standard) {
        var seen = (defaults.dictionary(forKey: newsKey) as? [String: Double]) ?? [:]
        seen[id] = 0
        defaults.set(seen, forKey: newsKey)
    }
}
