import Foundation

/// What friends are waiting on me for: friend requests, invites and asks. Only friend
/// things: my own to-dos and suggestions never go here.
struct InboxEntry: Identifiable, Equatable {
    enum Kind: Equatable {
        case request(Friends.Friend)
        case invite(Share)
        case ask(FriendAsk)
        /// "👀 Angel wants to see your work schedule" (40.7): answered in its sheet (40.9).
        case see(Friends.FreeAsk, Friends.Friend)
        /// "🏆 Angel challenged you": opens the challenge, where I pick my goal and habit.
        case challenge(Challenge)
    }

    /// Most important first.
    enum Group: Int, CaseIterable, Comparable {
        case today, whenYouCan, requests

        var title: String {
            switch self {
            case .today: "Needs you today"
            case .whenYouCan: "When you can"
            case .requests: "Friend requests"
            }
        }

        static func < (a: Group, b: Group) -> Bool { a.rawValue < b.rawValue }
    }

    let id: String
    let kind: Kind
    let group: Group
    /// When it happens, for sorting (soonest first).
    let when: Date?
    /// Marked "has to happen". Kept for sorting; friend things don't set it yet.
    let mustHappen: Bool
}

enum Inbox {
    /// All of it, sorted: by group, then must-happen, then soonest.
    static func entries(requests: [Friends.Friend], invites: [Share], asks: [FriendAsk],
                        sees: [(Friends.FreeAsk, Friends.Friend)] = [],
                        challenges: [Challenge] = [],
                        now: Date, calendar: Calendar) -> [InboxEntry] {
        func isToday(_ date: Date?) -> Bool { date.map { calendar.isDate($0, inSameDayAs: now) } ?? false }
        var list: [InboxEntry] = []
        for request in requests {
            list.append(InboxEntry(id: "request-" + request.id, kind: .request(request), group: .requests,
                                   when: nil, mustHappen: false))
        }
        for (ask, friend) in sees {
            list.append(InboxEntry(id: "see-" + ask.id + "-" + ask.level.rawValue, kind: .see(ask, friend),
                                   group: .whenYouCan, when: nil, mustHappen: false))
        }
        for challenge in challenges {
            list.append(InboxEntry(id: "challenge-" + challenge.id, kind: .challenge(challenge), group: .whenYouCan,
                                   when: nil, mustHappen: false))
        }
        for share in invites {
            let start = share.event?.startAt
            list.append(InboxEntry(id: "invite-" + share.id, kind: .invite(share),
                                   group: isToday(start) ? .today : .whenYouCan, when: start, mustHappen: false))
        }
        for ask in asks where ask.state == .asked {
            list.append(InboxEntry(id: "ask-" + ask.id, kind: .ask(ask),
                                   group: isToday(ask.start) ? .today : .whenYouCan, when: ask.start, mustHappen: false))
        }
        return list.sorted { a, b in
            if a.group != b.group { return a.group < b.group }
            if a.mustHappen != b.mustHappen { return a.mustHappen }
            switch (a.when, b.when) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.id < b.id
            }
        }
    }

    /// Home's fold: the few that matter most, minus what I said Later to.
    static func top(_ entries: [InboxEntry], later: Set<String>, count: Int = 3) -> [InboxEntry] {
        Array(entries.filter { !later.contains($0.id) }.prefix(count))
    }

    /// Not read yet: the bell's red number.
    static func unread(_ entries: [InboxEntry], read: Set<String>) -> Int {
        entries.filter { !read.contains($0.id) }.count
    }

    /// "First up: Dentist, 3:30 PM"
    static func firstUp(_ entries: [InboxEntry], calendar: Calendar = .current) -> String? {
        guard let first = entries.first else { return nil }
        let title = title(first)
        guard let when = first.when, first.group == .today, hasTime(first) else { return "First up: \(title)" }
        let time = when.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        return "First up: \(title), \(time)"
    }

    static func title(_ entry: InboxEntry) -> String {
        switch entry.kind {
        case .request(let friend): friend.displayName
        case .invite(let share): share.event?.title ?? share.listName ?? "An invite"
        case .ask(let ask): ask.title
        case .see(let ask, let friend): "\(friend.displayName) \(ask.level.asking)"
        case .challenge(let challenge): "\(challenge.emoji.isEmpty ? "🏆" : challenge.emoji) \(challenge.title)"
        }
    }

    private static func hasTime(_ entry: InboxEntry) -> Bool {
        switch entry.kind {
        case .invite(let share): share.event?.timePrecision == .exact
        case .ask(let ask): ask.precision == "exact"
        case .request, .see, .challenge: false
        }
    }

    // MARK: - What I've done with them (on this phone only)

    /// From before: my own to-dos put in the inbox. Not used any more; cleared once.
    static let oldSavedKey = "inboxSaved"
    static let laterKey = "inboxLater"
    static let readKey = "inboxRead"

    /// Entries kept off Home's fold.
    static func laterIds(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: laterKey) ?? [])
    }

    static func later(_ entryId: String, _ defaults: UserDefaults = .standard) {
        var ids = laterIds(defaults)
        ids.insert(entryId)
        defaults.set(Array(ids).sorted(), forKey: laterKey)
    }

    /// Undo after Later: back on Home's fold.
    static func unlater(_ entryId: String, _ defaults: UserDefaults = .standard) {
        var ids = laterIds(defaults)
        ids.remove(entryId)
        defaults.set(Array(ids).sorted(), forKey: laterKey)
    }

    static func readIds(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: readKey) ?? [])
    }

    /// Mark all read: only the red number goes. Everything stays, nobody is told.
    static func markRead(_ entries: [InboxEntry], _ defaults: UserDefaults = .standard) {
        let live = Set(entries.map(\.id))
        defaults.set(live.sorted(), forKey: readKey)
        // Forget Laters for things no longer waiting, so the list doesn't grow forever.
        defaults.set(laterIds(defaults).intersection(live).sorted(), forKey: laterKey)
    }

    /// Signed out: the next person starts clean.
    static func reset(_ defaults: UserDefaults = .standard) {
        for key in [oldSavedKey, laterKey, readKey, newsKey, foldHiddenKey, ActivityHistory.seenKey] { defaults.removeObject(forKey: key) }
    }

    // MARK: - Hiding the line on Home

    /// What was waiting when I swiped the Home line away. Only on this phone.
    static let foldHiddenKey = "inboxFoldHidden"

    /// Swipe the "waiting for you" line away: it stays gone until something new comes in.
    /// The bell still has everything.
    static func hideFold(_ entries: [InboxEntry], _ defaults: UserDefaults = .standard) {
        defaults.set(entries.map(\.id).sorted(), forKey: foldHiddenKey)
    }

    /// Shows when there's something I haven't hidden yet.
    static func foldShows(_ entries: [InboxEntry], _ defaults: UserDefaults = .standard) -> Bool {
        let hidden = Set(defaults.stringArray(forKey: foldHiddenKey) ?? [])
        return entries.contains { !hidden.contains($0.id) }
    }
}
