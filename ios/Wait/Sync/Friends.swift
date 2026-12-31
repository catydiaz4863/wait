import Foundation
import Observation

/// Friends and sharing, through the backend (backend/src/friends.ts, shares.ts).
/// Being friends shares nothing: only an event or a list I choose, one at a time.
@MainActor
@Observable
final class Friends {
    static let shared = Friends(sync: .shared, store: .shared)

    struct Friend: Codable, Equatable, Identifiable {
        var id: String
        var name: String?
        /// My setting: what they send me goes straight on my list (else it comes as an ask).
        var straightOn: Bool?
        /// Their setting for me: what I send them goes straight on their list.
        var letsMeAdd: Bool?
        /// Goes up each time they change their picture (0: none).
        var pictureRev: Int?
        /// They share when they're free with me.
        var sharesFree: Bool?
        /// I share when I'm free with them.
        var iShareFree: Bool?
        /// What they let me see now (section 40).
        var freeLevel: FreeTime.Level?
        /// What I let them see now, what it goes back to after a "For 1 hour", and when.
        var myFreeLevel: FreeTime.Level?
        var myFreeAlways: FreeTime.Level?
        /// ISO time, as the server sends it.
        var myFreeUntil: String?
        /// Their latest vibe ("social"), only if they show it to friends, and its label ("December").
        var vibe: String?
        var vibeLabel: String?
        /// Up to 2 challenge badges, only if they show them to friends ("gymRat").
        var badges: [String]?
        var displayName: String { name ?? "A friend" }
        /// "🐀 Gym Rat · 🏆 Challenger".
        var badgesText: String? {
            let known = (badges ?? []).compactMap(ChallengeBadges.Badge.init(rawValue:))
            return known.isEmpty ? nil : known.map { "\($0.emoji) \($0.title)" }.joined(separator: " · ")
        }
        /// What they let me see (older servers only said yes or no).
        var theirLevel: FreeTime.Level { freeLevel ?? (sharesFree == true ? .busy : .none) }
        /// What I let them see now.
        var myLevel: FreeTime.Level { myFreeLevel ?? (iShareFree == true ? .busy : .none) }
        /// What I picked for them, apart from a "For 1 hour".
        var myChosenLevel: FreeTime.Level { myFreeAlways ?? myLevel }
        /// When a "For 1 hour" ends.
        var myFreeUntilDate: Date? { myFreeUntil.flatMap(SyncWire.date(from:)) }
        /// "🦋 Social Butterfly · December".
        var vibeText: String? {
            guard let vibe = vibe.flatMap(Wrap.Vibe.init(rawValue:)) else { return nil }
            let label = vibeLabel ?? ""
            return "\(vibe.emoji) \(vibe.name)" + (label.isEmpty ? "" : " · \(label)")
        }
    }

    /// The name friends see; nil until I pick one.
    private(set) var myName: String?
    /// My profile came back from the server at least once (57.1 asks only then).
    private(set) var loadedOnce = false
    /// "K7M-4QX". Nil until loaded.
    private(set) var myCode: String?
    private(set) var friends: [Friend] = []
    /// People who asked to be my friend.
    private(set) var requests: [Friend] = []
    /// People I asked, still waiting.
    private(set) var sent: [Friend] = []
    /// People I blocked. Only I see this.
    private(set) var blocked: [Friend] = []
    private(set) var isLoading = false
    /// To-dos friends sent me, and ones I sent them (see FriendAsks.swift).
    private(set) var asksToMe: [FriendAsk] = []
    private(set) var asksFromMe: [FriendAsk] = []
    /// My picture's version on the server (0: none).
    private(set) var myPictureRev = 0
    /// Friends' busy times, for those who share them with me, and when I got them.
    private(set) var freeTimes: [String: (blocks: [FreeTime.Block], loadedAt: Date)] = [:]
    /// "Friends see when I'm free" is off: nobody sees anything.
    private(set) var freeOff = false
    /// "👀 Angel wants to see your work schedule", waiting for my answer.
    private(set) var freeAsks: [FreeAsk] = []

    struct FreeAsk: Codable, Equatable, Identifiable {
        var id: String
        var level: FreeTime.Level
    }

    private let sync: SyncService
    private let store: ItemStore
    private let session: URLSession

    init(sync: SyncService, store: ItemStore, session: URLSession = .shared) {
        self.sync = sync
        self.store = store
        self.session = session
    }

    /// Friends need an account and the real data. In test mode they're pretend
    /// (DemoFriends): nothing goes to the server.
    var isAvailable: Bool { isDemo || (sync.config != nil && sync.isBuiltIn) }
    /// Test mode: pretend friends, answered on this phone.
    var isDemo: Bool { store.isTesting }

    func friend(_ id: String) -> Friend? { friends.first { $0.id == id } }

    enum FriendError: LocalizedError {
        case unavailable, notFound, ownCode, tooMany, notFriends, noNudgesLeft, tooManyInvites, blocked, server(Int)

        var errorDescription: String? {
            switch self {
            case .unavailable: "Friends need you signed in, and test mode off."
            case .notFound: "No one has that code. Check it and try again?"
            case .ownCode: "That's your own code. Share it with a friend instead."
            case .tooMany: "That's a lot of codes for today. Try again tomorrow."
            case .notFriends: "You can only share with friends."
            case .noNudgesLeft: "No nudges left for this one. The scheduled ones still go."
            case .tooManyInvites: "You've invited them a few times already."
            case .blocked: "You blocked them. To add them again, unblock them first in You → Blocked."
            case .server(let code): "Something went wrong (\(code)). Try again in a bit."
            }
        }
    }

    // MARK: - Friends

    private struct ListResponse: Decodable {
        struct Me: Decodable { let name: String?; let code: String; let pictureRev: Int?; let freeOff: Bool? }
        let me: Me
        let friends: [Friend]
        let requests: [Friend]?
        let sent: [Friend]?
        let blocked: [Friend]?
        let freeAsks: [FreeAsk]?
    }

    func load() async {
        guard isAvailable else { return }
        isLoading = true
        defer { isLoading = false }
        guard let (data, code) = try? await send("v1/friends", method: "GET"), code == 200,
              let response = try? JSONDecoder().decode(ListResponse.self, from: data) else { return }
        // Only what changed is set: this runs every 20 seconds while the app is open, and
        // setting a value redraws every screen that shows it, even when it's the same.
        if myName != response.me.name { myName = response.me.name }
        if !loadedOnce { loadedOnce = true }
        if myCode != response.me.code { myCode = response.me.code }
        if friends != response.friends { friends = response.friends }
        if requests != (response.requests ?? []) { requests = response.requests ?? [] }
        if sent != (response.sent ?? []) { sent = response.sent ?? [] }
        if blocked != (response.blocked ?? []) { blocked = response.blocked ?? [] }
        if myPictureRev != (response.me.pictureRev ?? 0) { myPictureRev = response.me.pictureRev ?? 0 }
        if freeOff != (response.me.freeOff ?? false) { freeOff = response.me.freeOff ?? false }
        let asks = (response.freeAsks ?? []).filter { ask in friends.contains { $0.id == ask.id } }
        if freeAsks != asks { freeAsks = asks }
        await Pictures.shared.update(revs: Dictionary(
            uniqueKeysWithValues: friends.map { ($0.id, $0.pictureRev ?? 0) } + [("me", myPictureRev)]))
        await loadAsks()
        FreeTimeShare.shared.refresh()
    }

    func setName(_ name: String) async throws {
        let (_, code) = try await send("v1/friends/name", body: ["name": name])
        guard code == 200 else { throw FriendError.server(code) }
        myName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum Added {
        /// They got a request; friends once they accept.
        case requested(Friend)
        /// They'd asked me already, or we were friends: friends now.
        case friends(Friend)
    }

    /// Asks someone by their code.
    func add(code text: String) async throws -> Added {
        struct Response: Decodable { let friend: Friend?; let requested: Friend? }
        let (data, code) = try await send("v1/friends/add", body: ["code": text])
        switch code {
        case 200:
            let response = try JSONDecoder().decode(Response.self, from: data)
            if let friend = response.friend {
                if !friends.contains(where: { $0.id == friend.id }) { friends.append(friend) }
                requests.removeAll { $0.id == friend.id }
                return .friends(friend)
            }
            guard let asked = response.requested else { throw FriendError.server(code) }
            if !sent.contains(where: { $0.id == asked.id }) { sent.append(asked) }
            return .requested(asked)
        case 404: throw FriendError.notFound
        case 400: throw FriendError.ownCode
        case 409: throw FriendError.blocked
        case 429: throw FriendError.tooMany
        default: throw FriendError.server(code)
        }
    }

    func accept(_ request: Friend) async throws {
        struct Response: Decodable { let friend: Friend }
        let (data, code) = try await send("v1/friends/accept", body: ["id": request.id])
        requests.removeAll { $0.id == request.id }
        guard code == 200 else { throw code == 404 ? FriendError.notFound : FriendError.server(code) }
        let friend = (try? JSONDecoder().decode(Response.self, from: data).friend) ?? request
        if !friends.contains(where: { $0.id == friend.id }) { friends.append(friend) }
    }

    /// "Not now": their request goes away. They aren't told.
    func decline(_ request: Friend) async throws {
        let (_, code) = try await send("v1/friends/decline", body: ["id": request.id])
        guard code == 200 else { throw FriendError.server(code) }
        requests.removeAll { $0.id == request.id }
    }

    /// Unfriends, or takes back a request I sent. Works like blocking (B2, F2, F3): what
    /// they host leaves my app and they come off what I host, but we can add each other again.
    func remove(_ friend: Friend) async throws {
        let wasFriend = friends.contains { $0.id == friend.id }
        let (_, code) = try await send("v1/friends/remove", body: ["id": friend.id])
        guard code == 200 else { throw FriendError.server(code) }
        friends.removeAll { $0.id == friend.id }
        sent.removeAll { $0.id == friend.id }
        asksToMe.removeAll { $0.person == friend.id }
        asksFromMe.removeAll { $0.person == friend.id }
        freeTimes[friend.id] = nil
        Pictures.shared.forget(friend.id)
        store.removeFromCircles(friend.id)
        if wasFriend { await refreshAfterPartingWays() }
    }

    /// What we shared just changed on the server: plans, lists, occasions, challenges and
    /// the bell's history catch up, so what they hosted leaves this phone now.
    private func refreshAfterPartingWays() async {
        await sync.sync()
        await SharedPlans.shared.load()
        await Challenges.shared.load()
        await ActivityFeed.shared.load()
    }

    // MARK: - Blocking (see backend/src/block.ts)

    /// They can't reach me at all, and aren't told. They disappear as if they never existed (B1):
    /// what they host leaves my app, they come off what I host.
    func block(_ person: Friend) async throws {
        let (_, code) = try await send("v1/friends/block", body: ["id": person.id])
        guard code == 200 else { throw FriendError.server(code) }
        friends.removeAll { $0.id == person.id }
        requests.removeAll { $0.id == person.id }
        sent.removeAll { $0.id == person.id }
        asksToMe.removeAll { $0.person == person.id }
        asksFromMe.removeAll { $0.person == person.id }
        freeTimes[person.id] = nil
        Pictures.shared.forget(person.id)
        store.removeFromCircles(person.id)
        if !blocked.contains(where: { $0.id == person.id }) {
            blocked.append(Friend(id: person.id, name: person.name))
        }
        // What they hosted goes away here too.
        await refreshAfterPartingWays()
    }

    enum ReportReason: String, CaseIterable, Identifiable {
        case harassment, spam, inappropriate, other
        var id: String { rawValue }
        var title: String {
            switch self {
            case .harassment: return "Harassing or bullying me"
            case .spam: return "Spam or a stranger"
            case .inappropriate: return "Inappropriate name or picture"
            case .other: return "Something else"
            }
        }
    }

    /// Tells us about someone, so we can look within a few days. They aren't told.
    func report(_ person: Friend, reason: ReportReason, note: String) async throws {
        let (_, code) = try await send("v1/friends/report",
                                       body: ["id": person.id, "reason": reason.rawValue, "note": note])
        guard code == 200 else { throw FriendError.server(code) }
    }

    /// Doesn't make us friends again: we'd add each other with our codes.
    func unblock(_ person: Friend) async throws {
        let (_, code) = try await send("v1/friends/unblock", body: ["id": person.id])
        guard code == 200 else { throw FriendError.server(code) }
        blocked.removeAll { $0.id == person.id }
    }

    /// Friends whose name starts with (or has a word starting with) what I typed.
    func matching(_ text: String) -> [Friend] { Self.matching(text, in: friends) }

    /// Accents and case don't matter: "an" finds Ángel. A friend with no name yet
    /// shows as "A friend", so typing "friend" still finds them.
    nonisolated static func matching(_ text: String, in friends: [Friend]) -> [Friend] {
        func fold(_ string: String) -> String {
            string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let typed = fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !typed.isEmpty else { return [] }
        return friends.filter { friend in
            let name = fold(friend.displayName)
            return name.hasPrefix(typed)
                || name.split(whereSeparator: { $0 == " " || $0 == "-" }).contains { $0.hasPrefix(typed) }
        }
    }

    /// The friend a name in a plan means ("Angel" or "angel ruiz" for Ángel Ruiz): the
    /// whole name or its first word, accents and case aside. Nil when none or more than
    /// one friend fits, so a namesake is never invited by mistake.
    func friend(named name: String) -> Friend? { Self.friend(named: name, in: friends) }

    nonisolated static func friend(named name: String, in friends: [Friend]) -> Friend? {
        func fold(_ string: String) -> String {
            string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let typed = fold(name)
        guard !typed.isEmpty else { return nil }
        let fits = friends.filter { friend in
            guard let full = friend.name.map(fold), !full.isEmpty else { return false }
            return full == typed || full.split(separator: " ").first.map(String.init) == typed
        }
        if fits.count == 1 { return fits[0] }
        guard fits.isEmpty else { return nil }
        // Spelled another way or misheard ("kat" for Cat, "has bunny" for Hasbanny):
        // the same sounds, and still only when exactly one friend fits.
        let typedSound = soundKey(typed)
        guard typedSound.count >= 2 else { return nil }
        let soundsLike = friends.filter { friend in
            guard let full = friend.name.map(fold), !full.isEmpty else { return false }
            let first = full.split(separator: " ").first.map(String.init) ?? full
            return soundKey(full) == typedSound || soundKey(first) == typedSound
        }
        return soundsLike.count == 1 ? soundsLike[0] : nil
    }

    /// Everyone, closest to what I typed first: for "Who's this for?".
    nonisolated static func closest(to name: String, in friends: [Friend]) -> [Friend] {
        let typed = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter(\.isLetter)
        func distance(_ friend: Friend) -> Int {
            let full = (friend.name ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            let first = full.split(separator: " ").first.map(String.init) ?? full
            return min(editDistance(typed, first.filter(\.isLetter)), editDistance(typed, full.filter(\.isLetter)))
        }
        return friends.enumerated()
            .sorted { (distance($0.element), $0.offset) < (distance($1.element), $1.offset) }
            .map(\.element)
    }

    /// How a name sounds, roughly: "Cat" and "Kat" → "kt"; "Hasbanny" and "has bunny" → "hsbn".
    /// Letters only; c/k/q, s/z, f/ph and i/y are the same; vowels after the first letter
    /// and doubled letters don't count.
    nonisolated static func soundKey(_ name: String) -> String {
        var text = name.lowercased()
            .folding(options: [.diacriticInsensitive], locale: nil)
            .filter(\.isLetter)
        for (from, to) in [("ph", "f"), ("ck", "k"), ("ce", "se"), ("ci", "si"), ("cy", "sy"), ("c", "k"),
                           ("q", "k"), ("x", "ks"), ("z", "s"), ("y", "i"), ("w", "u")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        guard let first = text.first else { return "" }
        var key = String(first)
        for char in text.dropFirst() where !"aeiouh".contains(char) {
            if key.last != char { key.append(char) }
        }
        return key
    }

    nonisolated static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var previous = row[0]
            row[0] = i
            for j in 1...b.count {
                let current = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = current
            }
        }
        return row[b.count]
    }

    /// What can be shared: a dated plan or to-do of my own, not a repeating one, a work
    /// session or something with a deadline, and still open.
    nonisolated static func canShare(_ item: Item) -> Bool {
        item.timePrecision != .none && item.repeatRule == nil && item.sessionFor == nil
            && item.dueAt == nil && item.status == .open
    }

    // MARK: - Sharing

    private struct ShareRequest: Encodable {
        let kind: String
        let id: String
        let rows: [SyncWire.SharePush]
        let invite: [String]
        let summary: String?
    }

    /// Shares a plan with friends: it shows up as an invite on their phones.
    func share(_ item: Item, with friendIds: [String]) async throws {
        if let share = store.share(for: item.id), share.isGoing {
            for id in friendIds { try await invite(share, friendId: id) }
            return
        }
        let request = ShareRequest(
            kind: "event", id: item.id, rows: [.event(item, known: nil)], invite: friendIds,
            summary: Self.summary(SharedEvent(item)))
        try await create(request, share: Share(
            id: item.id, kind: .event, createdBy: "", myStatus: "going", members: [], nudgesForMe: [], myNudges: [],
            event: SharedEvent(item), listName: nil), invited: friendIds)
    }

    /// Shares a list and everything on it.
    func share(_ list: ItemList, with friendIds: [String]) async throws {
        if let share = store.share(for: list.id), share.isGoing {
            for id in friendIds { try await invite(share, friendId: id) }
            return
        }
        let entries = store.entries.filter { $0.listId == list.id }
        let request = ShareRequest(
            kind: "list", id: list.id,
            rows: [SyncWire.SharePush.list(list)] + entries.prefix(400).map { SyncWire.SharePush.entry($0) },
            invite: friendIds, summary: "A list: \(list.name)")
        try await create(request, share: Share(
            id: list.id, kind: .list, createdBy: "", myStatus: "going", members: [], nudgesForMe: [], myNudges: [],
            event: nil, listName: list.name), invited: friendIds)
    }

    private func create(_ request: ShareRequest, share: Share, invited: [String]) async throws {
        let (_, code) = try await send("v1/shares", encodable: request)
        switch code {
        case 200: break
        case 403: throw FriendError.notFriends
        default: throw FriendError.server(code)
        }
        var share = share
        share.members = [Share.Member(id: "me", name: myName, status: "going", me: true)]
            + invited.map { Share.Member(id: $0, name: friend($0)?.name, status: "invited", me: false) }
        store.sharedFromHere(share)
        await sync.sync()
    }

    /// Invites a friend, or asks again after a no ("let's try again").
    func invite(_ share: Share, friendId: String) async throws {
        let summary = share.event.map(Self.summary) ?? share.listName.map { "A list: \($0)" }
        var body: [String: String] = ["groupId": share.id, "friendId": friendId]
        body["summary"] = summary
        let (_, code) = try await send("v1/shares/invite", body: body)
        switch code {
        case 200: break
        case 429: throw FriendError.tooManyInvites
        case 403: throw FriendError.notFriends
        default: throw FriendError.server(code)
        }
        await sync.sync()
    }

    /// "Others can only look" on a list I shared (48.11). Only I can turn it on or off.
    func setViewOnly(_ share: Share, _ on: Bool) async throws {
        let (_, code) = try await send("v1/shares/view-only", encodable: ViewOnly(groupId: share.id, on: on))
        guard code == 200 else { throw FriendError.server(code) }
        var changed = share
        changed.viewOnly = on
        store.updateShare(changed)
        await sync.sync()
    }

    /// L2: the owner takes someone off a list. They aren't told; it leaves their phone.
    func remove(_ member: Share.Member, from share: Share) async throws {
        struct Body: Encodable { let groupId: String; let who: String }
        let (_, code) = try await send("v1/shares/remove", encodable: Body(groupId: share.id, who: member.id))
        guard code == 200 else { throw FriendError.server(code) }
        var changed = share
        changed.members.removeAll { $0.id == member.id }
        store.updateShare(changed)
        await sync.sync()
    }

    private struct ViewOnly: Encodable {
        let groupId: String
        let on: Bool
    }

    /// "Heading to the store" (48.4): tells the others on the list so they can add things.
    /// Never says where I am. Returns how many were told; nil if I said so too recently.
    func headingToStore(_ share: Share) async throws -> Int? {
        let (data, code) = try await send("v1/shares/heading", body: ["groupId": share.id])
        if code == 429 { return nil }
        guard code == 200 else { throw FriendError.server(code) }
        struct Told: Decodable { let told: Int }
        return (try? JSONDecoder().decode(Told.self, from: data))?.told ?? 0
    }

    /// Circles a list was shared with (48.4): someone added to one later gets the list too.
    /// Kept on this phone, like circles themselves.
    nonisolated static let circleListsKey = "circleLists"

    func remember(circles: [String], for listId: String, _ defaults: UserDefaults = .standard) {
        guard !circles.isEmpty else { return }
        var all = defaults.dictionary(forKey: Self.circleListsKey) as? [String: [String]] ?? [:]
        all[listId] = Array(Set((all[listId] ?? []) + circles)).sorted()
        defaults.set(all, forKey: Self.circleListsKey)
    }

    /// After a circle changes: invites anyone new in it to the lists shared with it.
    func inviteNewMembers(of circle: FriendCircle, _ defaults: UserDefaults = .standard) async {
        let all = defaults.dictionary(forKey: Self.circleListsKey) as? [String: [String]] ?? [:]
        for (listId, circles) in all where circles.contains(circle.id) {
            // Only the owner decides who's on a list (51.9).
            guard let share = store.share(for: listId), share.isGoing, share.isMine else { continue }
            let onIt = Set(share.members.filter { !$0.hasDeclined }.map(\.id))
            for friendId in circle.members where !onIt.contains(friendId) && friend(friendId) != nil {
                try? await invite(share, friendId: friendId)
            }
        }
    }

    /// Going, or can't make it (also later, to leave it).
    func answer(_ share: Share, going: Bool) async throws {
        try await answer(share, going ? .yes : .no)
    }

    /// Yes, maybe or can't go (36.2), changed anytime. `keep`: a can't-go stays on my
    /// calendar crossed out (nil: my setting). The sync confirms it.
    func answer(_ share: Share, _ rsvp: SharedPlan.Rsvp, keep: Bool? = nil) async throws {
        let (_, code) = try await send(
            "v1/shares/answer", encodable: Answer(groupId: share.id, answer: rsvp.rawValue, going: rsvp == .yes))
        guard code == 200 else { throw FriendError.server(code) }
        let status = rsvp == .yes ? "going" : rsvp == .maybe ? "maybe" : "declined"
        let members = share.members.map { member in
            var member = member
            if member.me { member.status = status }
            return member
        }
        if isDemo, rsvp != .no {
            // No server to send the plan: it goes on my calendar from here.
            var joined = share
            joined.myStatus = status
            joined.members = members
            store.updateShare(joined)
            if let event = share.event, !store.items.contains(where: { $0.id == event.id }) {
                var item = event.newItem
                if rsvp == .maybe { item.firmness = .tentative }
                store.add([item], detail: "shared")
            }
            return
        }
        // Shown right away; the sync confirms it.
        store.applyShares(groups: [SyncWire.RemoteGroup(
            id: share.id, kind: share.kind.rawValue, createdBy: share.createdBy, cancelled: false,
            viewOnly: share.viewOnly, myStatus: status, members: members, nudgesForMe: rsvp == .yes ? share.nudgesForMe : [],
            myNudges: share.myNudges)], rows: [],
            keepCantGo: keep ?? CantGo.keepsWithoutAsking)
        await sync.sync()
    }

    /// The old field (`going`) too, for a backend from before maybe.
    private struct Answer: Encodable { let groupId: String; let answer: String; let going: Bool }

    // MARK: - Nudges

    /// "Nudge Angel" right now. Returns how many are left (3 per event, per person).
    @discardableResult
    func nudge(_ share: Share, friendId: String) async throws -> Int {
        struct Left: Decodable { let left: Int }
        let name = share.event?.title ?? "your plan"
        let when = share.event?.whenText().map { " · \($0)" } ?? ""
        let (data, code) = try await send(
            "v1/shares/nudge", body: ["groupId": share.id, "to": friendId, "text": "Don't forget: \(name)\(when)"])
        switch code {
        case 200:
            let left = (try? JSONDecoder().decode(Left.self, from: data).left) ?? 0
            var updated = share
            if let index = updated.myNudges.firstIndex(where: { $0.to == friendId }) {
                updated.myNudges[index].sent = Share.nudgesNow - left
            } else {
                updated.myNudges.append(Share.MyNudge(to: friendId, sent: Share.nudgesNow - left, minutesBefore: []))
            }
            store.updateShare(updated)
            return left
        case 429: throw FriendError.noNudgesLeft
        default: throw FriendError.server(code)
        }
    }

    /// Scheduled nudges ("1 week before", "1 day before"). Their phone sets them.
    func setNudges(_ share: Share, friendId: String, minutesBefore: [Int]) async throws {
        let sorted = Array(Set(minutesBefore)).sorted(by: >)
        let (_, code) = try await send("v1/shares/nudges", encodable: Nudges(groupId: share.id, to: friendId, minutesBefore: sorted))
        guard code == 200 else { throw FriendError.server(code) }
        var updated = share
        if let index = updated.myNudges.firstIndex(where: { $0.to == friendId }) {
            updated.myNudges[index].minutesBefore = sorted
        } else {
            updated.myNudges.append(Share.MyNudge(to: friendId, sent: 0, minutesBefore: sorted))
        }
        store.updateShare(updated)
    }

    private struct Nudges: Encodable { let groupId: String; let to: String; let minutesBefore: [Int] }

    // MARK: - Asks ("remind Angel to…")

    private struct AsksResponse: Decodable {
        let toMe: [FriendAsk]
        let fromMe: [FriendAsk]
    }

    /// What friends sent me and what I sent them; then my list catches up.
    func loadAsks() async {
        guard let (data, code) = try? await send("v1/asks", method: "GET"), code == 200,
              let response = try? JSONDecoder().decode(AsksResponse.self, from: data) else { return }
        asksToMe = response.toMe
        asksFromMe = response.fromMe
        await reconcileAsks()
    }

    enum AskError: LocalizedError {
        case tooMany, noNudgesLeft, finished
        var errorDescription: String? {
            switch self {
            case .tooMany: return "They already have 5 open things from you. Wait till they finish one."
            case .noNudgesLeft: return "You've nudged 3 times already. That's the most, so it doesn't feel like pestering."
            case .finished: return "They already finished or dropped it."
            }
        }
    }

    /// Sends it. "added" means it went straight on their list; "asked", they'll get an ask.
    @discardableResult
    func sendAsk(_ draft: FriendAskDraft, to friend: Friend) async throws -> FriendAsk.State {
        struct Response: Decodable { let state: FriendAsk.State }
        let (data, code) = try await send("v1/asks", body: draft.wire(to: friend.id))
        switch code {
        case 200:
            let state = try JSONDecoder().decode(Response.self, from: data).state
            asksFromMe.removeAll { $0.id == draft.id }
            let start = draft.item.timePrecision == .none ? nil : draft.item.startAt.map(FriendAsk.wireDate)
            asksFromMe.append(FriendAsk(
                id: draft.id, person: friend.id, name: friend.displayName, title: draft.item.title, startsAt: start,
                precision: draft.wire(to: friend.id)["precision"] ?? "none", state: state))
            return state
        case 403: throw FriendError.notFriends
        case 429: throw AskError.tooMany
        default: throw FriendError.server(code)
        }
    }

    /// Add it / No thanks on an ask sent to me.
    func answerAsk(_ ask: FriendAsk, add: Bool) async throws {
        try await answer(ask.id, add ? "add" : "decline")
        if add {
            setState(.added, of: ask.id)
            await reconcileAsks()
        } else {
            asksToMe.removeAll { $0.id == ask.id }
        }
    }

    /// 👋 the friend about what I asked: about it, or just a wave. 3 in all.
    func nudgeAsk(_ ask: FriendAsk, just: Bool) async throws {
        struct Response: Decodable { let nudges: Int }
        let (data, code) = try await send("v1/asks/nudge", encodable: NudgeBody(id: ask.id, just: just))
        switch code {
        case 200:
            let nudges = (try? JSONDecoder().decode(Response.self, from: data).nudges) ?? FriendAsk.maxNudges
            if let index = asksFromMe.firstIndex(where: { $0.id == ask.id }) { asksFromMe[index].nudges = nudges }
        case 429:
            if let index = asksFromMe.firstIndex(where: { $0.id == ask.id }) { asksFromMe[index].nudges = FriendAsk.maxNudges }
            throw AskError.noNudgesLeft
        case 409:
            await loadAsks()
            throw AskError.finished
        case 403: throw FriendError.notFriends
        default: throw FriendError.server(code)
        }
    }

    /// I don't need it anymore: it's off their list too.
    func dropAsk(_ ask: FriendAsk) async throws {
        let (_, code) = try await send("v1/asks/drop", body: ["id": ask.id])
        switch code {
        case 200: if let index = asksFromMe.firstIndex(where: { $0.id == ask.id }) { asksFromMe[index].state = .cancelled }
        case 409:
            await loadAsks()
            throw AskError.finished
        default: throw FriendError.server(code)
        }
    }

    /// Whether what this friend sends me goes straight on my list.
    func setStraightOn(_ on: Bool, for friend: Friend) async throws {
        let (_, code) = try await send("v1/friends/trust", encodable: TrustBody(id: friend.id, straightOn: on))
        guard code == 200 else { throw FriendError.server(code) }
        if let index = friends.firstIndex(where: { $0.id == friend.id }) { friends[index].straightOn = on }
    }


    private struct TrustBody: Encodable { let id: String; let straightOn: Bool }
    private struct NudgeBody: Encodable { let id: String; let just: Bool }

    private func setState(_ state: FriendAsk.State, of id: String) {
        if let index = asksToMe.firstIndex(where: { $0.id == id }) { asksToMe[index].state = state }
    }

    private func answer(_ id: String, _ answer: String) async throws {
        let (_, code) = try await send("v1/asks/answer", body: ["id": id, "answer": answer])
        // 409: already further along (done on another phone): nothing to do.
        guard code == 200 || code == 409 else { throw FriendError.server(code) }
    }

    private static let madeKey = "friendAsksMade"

    /// Puts what friends added on my list, and tells them when I finish or remove it.
    func reconcileAsks() async {
        var made = Set(UserDefaults.standard.stringArray(forKey: Self.madeKey) ?? [])
        for step in AskSync.steps(toMe: asksToMe, items: store.items, made: made) {
            switch step {
            case .make(let item):
                store.add([item], detail: "friend")
                made.insert(item.id)
            case .answer(let id, let answer):
                guard (try? await self.answer(id, answer)) != nil else { continue }
                setState(answer == "done" ? .done : .removed, of: id)
            case .remove(let id):
                if let item = store.items.first(where: { $0.id == id }) { store.delete(item) }
            }
        }
        // Only ones still around need remembering.
        made.formIntersection(asksToMe.map(\.id))
        UserDefaults.standard.set(Array(made), forKey: Self.madeKey)
    }

    // MARK: - Free time (see FreeTime.swift)

    /// What this friend sees of me (40.6, 40.8).
    func setLevel(_ level: FreeTime.Level, with friend: Friend) async throws {
        let (_, code) = try await send("v1/free/share", encodable: ["id": friend.id, "level": level.rawValue])
        guard code == 200 else { throw code == 404 ? FriendError.notFriends : FriendError.server(code) }
        if let index = friends.firstIndex(where: { $0.id == friend.id }) {
            friends[index].myFreeLevel = level
            friends[index].myFreeAlways = level
            friends[index].myFreeUntil = nil
            friends[index].iShareFree = level != .none
        }
        if level != .none { freeOff = false }
        FreeTimeShare.shared.refresh(force: true)
    }

    /// F5: "Everything for 24 hours", then it goes back to what I picked by itself.
    func shareEverythingForADay(with friend: Friend) async throws {
        struct Body: Encodable { let id: String; let level: String; let hours: Int }
        struct Response: Decodable { let until: String? }
        let (data, code) = try await send("v1/free/share", encodable: Body(id: friend.id, level: FreeTime.Level.all.rawValue, hours: 24))
        guard code == 200 else { throw code == 404 ? FriendError.notFriends : FriendError.server(code) }
        if let index = friends.firstIndex(where: { $0.id == friend.id }) {
            friends[index].myFreeAlways = friends[index].myChosenLevel
            friends[index].myFreeLevel = .all
            friends[index].myFreeUntil = (try? JSONDecoder().decode(Response.self, from: data))?.until
            friends[index].iShareFree = true
        }
        freeOff = false
        FreeTimeShare.shared.refresh(force: true)
    }

    /// Before section 40: on is free and busy, off is nothing.
    func setSharesFree(_ on: Bool, with friend: Friend) async throws {
        try await setLevel(on ? .busy : .none, with: friend)
    }

    /// "Friends see when I'm free" (40.8): off, nobody sees anything and nothing is kept;
    /// back on, every friend sees free and busy.
    func setFreeOff(_ off: Bool) async throws {
        struct Body: Encodable { let off: Bool }
        let (_, code) = try await send("v1/free/off", encodable: Body(off: off))
        guard code == 200 else { throw FriendError.server(code) }
        freeOff = off
        for index in friends.indices {
            if off {
                friends[index].myFreeLevel = FreeTime.Level.none
                friends[index].myFreeAlways = FreeTime.Level.none
                friends[index].myFreeUntil = nil
                friends[index].iShareFree = false
            } else if friends[index].myLevel == .none {
                friends[index].myFreeLevel = .busy
                friends[index].myFreeAlways = .busy
                friends[index].iShareFree = true
            }
        }
        FreeTimeShare.shared.refresh(force: true)
    }

    /// "Ask to see more" (40.5, 40.7). Always looks the same, whatever they answered before.
    func askToSee(_ level: FreeTime.Level, of friend: Friend) async throws {
        let (_, code) = try await send("v1/free/ask", encodable: ["id": friend.id, "level": level.rawValue])
        guard code == 200 else { throw code == 404 ? FriendError.notFriends : FriendError.server(code) }
    }

    enum FreeAnswer: String { case hour, always, notnow, decline }

    /// For 1 hour · Always · Not now · Decline (40.9). They aren't told which.
    func answer(_ ask: FreeAsk, _ answer: FreeAnswer) async throws {
        let (_, code) = try await send("v1/free/answer", encodable: ["id": ask.id, "answer": answer.rawValue])
        freeAsks.removeAll { $0.id == ask.id }
        guard code == 200 || code == 404 else { throw FriendError.server(code) }
        if answer == .hour || answer == .always { await load() }
        FreeTimeShare.shared.refresh(force: true)
    }

    /// Anyone sees my free time.
    var sharesFreeWithAnyone: Bool { friends.contains { $0.myLevel != .none } }

    /// The most any friend sees of me now: no more than this leaves the phone.
    var mostIShare: FreeTime.Level { friends.map(\.myLevel).max() ?? .none }

    /// My busy times for the coming week. False when it didn't go through.
    func uploadBusy(_ blocks: [FreeTime.Wire]) async -> Bool {
        guard isAvailable else { return false }
        struct Body: Encodable { let blocks: [FreeTime.Wire] }
        return (try? await send("v1/free/blocks", encodable: Body(blocks: blocks)))?.1 == 200
    }

    /// A friend's busy times, as much as they share with me. Kept a few minutes.
    func loadFree(of friend: Friend, force: Bool = false) async {
        guard friend.theirLevel != .none else {
            freeTimes[friend.id] = nil
            return
        }
        if !force, let cached = freeTimes[friend.id], Date().timeIntervalSince(cached.loadedAt) < 10 * 60 { return }
        struct Response: Decodable { let shared: Bool; let blocks: [FreeTime.Wire] }
        guard let (data, code) = try? await send("v1/free/of", body: ["id": friend.id]), code == 200,
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return }
        freeTimes[friend.id] = response.shared ? (FreeTime.blocks(response.blocks), Date()) : nil
    }

    /// Friends who share when they're free, with their busy times (loads what's missing).
    func freeFriends() async -> [(friend: Friend, busy: [FreeTime.Block])] {
        var out: [(Friend, [FreeTime.Block])] = []
        for friend in friends where friend.theirLevel != .none {
            await loadFree(of: friend)
            if let busy = freeTimes[friend.id]?.blocks { out.append((friend, busy)) }
        }
        return out
    }

    // MARK: - Pictures

    /// My picture (a small JPEG), or nil to take it off. Returns the new version.
    func setPicture(_ jpeg: Data?) async throws {
        struct Response: Decodable { let rev: Int }
        let (data, code) = try await send("v1/picture", body: ["data": jpeg?.base64EncodedString() ?? ""])
        guard code == 200 else { throw FriendError.server(code) }
        myPictureRev = (try? JSONDecoder().decode(Response.self, from: data).rev) ?? myPictureRev + 1
    }

    /// "Show my vibe to friends": my latest vibe, or nil to stop showing it.
    func setVibe(_ vibe: Wrap.Vibe?, label: String) async throws {
        let (_, code) = try await send("v1/vibe", body: ["vibe": vibe?.rawValue ?? "", "label": label])
        guard code == 200 else { throw FriendError.server(code) }
    }

    /// "Show my badges to friends": up to 2, or none to stop showing them.
    func setBadges(_ badges: [String]) async throws {
        struct Body: Encodable { let badges: [String] }
        let (_, code) = try await send("v1/badges", encodable: Body(badges: Array(badges.prefix(2))))
        guard code == 200 else { throw FriendError.server(code) }
    }

    /// Someone's picture ("me" for mine), or nil if they have none.
    func picture(of id: String) async -> Data?? {
        struct Response: Decodable { let data: String? }
        guard let (data, code) = try? await send("v1/picture/of", body: ["id": id]), code == 200,
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return .some(response.data.flatMap { Data(base64Encoded: $0) })
    }

    /// Signed out: nothing of friends stays on this phone.
    func forget() {
        myName = nil
        loadedOnce = false
        myCode = nil
        friends = []
        requests = []
        sent = []
        blocked = []
        asksToMe = []
        asksFromMe = []
        freeTimes = [:]
        freeOff = false
        freeAsks = []
        myPictureRev = 0
    }

    // MARK: - Push

    /// Where to send this phone invites, changes and nudges.
    func registerPush(token: Data) async {
        guard isAvailable else { return }
        let hex = token.map { String(format: "%02x", $0) }.joined()
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        // The build too, so "a new wait. is ready" only reaches phones on older ones.
        let build = UpdateNotice.build(from: Bundle.main.infoDictionary ?? [:])
        UserDefaults.standard.set(hex, forKey: Self.pushTokenKey)
        // My quiet hours and time zone: friends' pushes wait until they end (N12).
        let rules = NotificationRules.standard
        let body = PushToken(
            token: hex, sandbox: sandbox, build: build,
            quietStart: rules.quietStartHour * 60 + rules.quietStartMinute,
            quietEnd: rules.quietEndHour * 60 + rules.quietEndMinute,
            tz: TimeZone.current.identifier)
        if (try? await send("v1/push/token", encodable: body))?.1 == 200 {
            UserDefaults.standard.set(body.settingsKey, forKey: Self.pushSettingsKey)
        }
    }

    /// Coming back to the app: if my quiet hours or time zone changed, the server hears it.
    func refreshPushSettings() async {
        guard let hex = Self.lastPushToken, let token = Self.data(fromHex: hex) else { return }
        let rules = NotificationRules.standard
        let now = "\(rules.quietStartHour * 60 + rules.quietStartMinute)-\(rules.quietEndHour * 60 + rules.quietEndMinute)-\(TimeZone.current.identifier)"
        guard UserDefaults.standard.string(forKey: Self.pushSettingsKey) != now else { return }
        await registerPush(token: token)
    }

    nonisolated private static let pushSettingsKey = "push.lastSettings"

    nonisolated private static func data(fromHex hex: String) -> Data? {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            guard let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex),
                  let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    /// This phone's push address, so signing out can take it off the account (N5).
    nonisolated static var lastPushToken: String? { UserDefaults.standard.string(forKey: pushTokenKey) }
    nonisolated private static let pushTokenKey = "push.lastToken"

    private struct PushToken: Encodable {
        let token: String
        let sandbox: Bool
        let build: Int
        let quietStart: Int
        let quietEnd: Int
        let tz: String
        var settingsKey: String { "\(quietStart)-\(quietEnd)-\(tz)" }
    }

    /// The next day's big cards, so the server can start them while the app is closed
    /// (see LiveCards). False when it didn't go through.
    func uploadCards(_ upload: LiveCards.Upload) async -> Bool {
        guard isAvailable else { return false }
        return (try? await send("v1/cards", encodable: upload))?.1 == 200
    }

    // MARK: - Helpers

    /// "Date night · Sat, Dec 13 · 5:00 PM", for the invite.
    static func summary(_ event: SharedEvent) -> String {
        [event.title, event.whenText()].compactMap { $0 }.joined(separator: " · ")
    }

    private func send(_ path: String, body: [String: String]) async throws -> (Data, Int) {
        try await send(path, encodable: body)
    }

    private func send(_ path: String, method: String = "POST", encodable: (any Encodable)? = nil) async throws -> (Data, Int) {
        guard isAvailable else { throw FriendError.unavailable }
        if isDemo {
            let body = try encodable.map { try SyncWire.makeEncoder().encode($0) }
            return DemoFriends.shared.respond(path, method: method, body: body)
        }
        guard let config = sync.config else { throw FriendError.unavailable }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let encodable {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try SyncWire.makeEncoder().encode(encodable)
        }
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            // Offline: answers and invites wait on the phone and go once it's back (X2).
            try FriendOutbox.hold(path, body: request.httpBody, after: error)
        }
    }
}
