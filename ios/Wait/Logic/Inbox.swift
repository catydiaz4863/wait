import Foundation

/// Everything waiting on me in one place: friend requests, invites, asks, and my own things I said "Later" to.
struct InboxEntry: Identifiable, Equatable {
    enum Kind: Equatable {
        case request(Friends.Friend)
        case invite(Share)
        case ask(FriendAsk)
        /// One of my own to-dos, put aside with Later.
        case saved(Item)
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
    /// Marked "has to happen".
    let mustHappen: Bool
}

enum Inbox {
    /// All of it, sorted: by group, then must-happen, then soonest.
    static func entries(requests: [Friends.Friend], invites: [Share], asks: [FriendAsk], saved: [Item],
                        now: Date, calendar: Calendar) -> [InboxEntry] {
        func isToday(_ date: Date?) -> Bool { date.map { calendar.isDate($0, inSameDayAs: now) } ?? false }
        var list: [InboxEntry] = []
        for request in requests {
            list.append(InboxEntry(id: "request-" + request.id, kind: .request(request), group: .requests,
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
        for item in saved where item.deletedAt == nil && (item.status == .open || item.status == .waiting) {
            let when = item.startAt ?? item.dueAt
            let must = item.importance == .must
            let today = must || isToday(when) || (when.map { $0 < now } ?? false)
            list.append(InboxEntry(id: "saved-" + item.id, kind: .saved(item),
                                   group: today ? .today : .whenYouCan, when: when, mustHappen: must))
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
        case .saved(let item): item.title
        }
    }

    private static func hasTime(_ entry: InboxEntry) -> Bool {
        switch entry.kind {
        case .invite(let share): share.event?.timePrecision == .exact
        case .ask(let ask): ask.precision == "exact"
        case .saved(let item): item.startAt != nil && item.timePrecision == .exact
        case .request: false
        }
    }

    // MARK: - What I've done with them (on this phone only)

    static let savedKey = "inboxSaved"
    static let laterKey = "inboxLater"
    static let readKey = "inboxRead"

    /// My own to-dos I said Later to.
    static func savedIds(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: savedKey) ?? [])
    }

    static func save(_ itemId: String, _ defaults: UserDefaults = .standard) {
        var ids = savedIds(defaults)
        ids.insert(itemId)
        defaults.set(Array(ids).sorted(), forKey: savedKey)
    }

    static func unsave(_ itemId: String, _ defaults: UserDefaults = .standard) {
        var ids = savedIds(defaults)
        ids.remove(itemId)
        defaults.set(Array(ids).sorted(), forKey: savedKey)
    }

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
        for key in [savedKey, laterKey, readKey, newsKey] { defaults.removeObject(forKey: key) }
    }
}
