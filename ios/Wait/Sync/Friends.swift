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
        var displayName: String { name ?? "A friend" }
    }

    /// The name friends see; nil until I pick one.
    private(set) var myName: String?
    /// "K7M-4QX". Nil until loaded.
    private(set) var myCode: String?
    private(set) var friends: [Friend] = []
    private(set) var isLoading = false

    private let sync: SyncService
    private let store: ItemStore
    private let session: URLSession

    init(sync: SyncService, store: ItemStore, session: URLSession = .shared) {
        self.sync = sync
        self.store = store
        self.session = session
    }

    /// Friends need an account and the real data (not test mode).
    var isAvailable: Bool { sync.config != nil && sync.isBuiltIn && !store.isTesting }

    func friend(_ id: String) -> Friend? { friends.first { $0.id == id } }

    enum FriendError: LocalizedError {
        case unavailable, notFound, ownCode, tooMany, notFriends, noNudgesLeft, tooManyInvites, server(Int)

        var errorDescription: String? {
            switch self {
            case .unavailable: "Friends need you signed in, and test mode off."
            case .notFound: "No one has that code. Check it and try again?"
            case .ownCode: "That's your own code. Share it with a friend instead."
            case .tooMany: "That's a lot of codes for today. Try again tomorrow."
            case .notFriends: "You can only share with friends."
            case .noNudgesLeft: "No nudges left for this one. The scheduled ones still go."
            case .tooManyInvites: "You've invited them a few times already."
            case .server(let code): "Something went wrong (\(code)). Try again in a bit."
            }
        }
    }

    // MARK: - Friends

    private struct ListResponse: Decodable {
        struct Me: Decodable { let name: String?; let code: String }
        let me: Me
        let friends: [Friend]
    }

    func load() async {
        guard isAvailable else { return }
        isLoading = true
        defer { isLoading = false }
        guard let (data, code) = try? await send("v1/friends", method: "GET"), code == 200,
              let response = try? JSONDecoder().decode(ListResponse.self, from: data) else { return }
        myName = response.me.name
        myCode = response.me.code
        friends = response.friends
    }

    func setName(_ name: String) async throws {
        let (_, code) = try await send("v1/friends/name", body: ["name": name])
        guard code == 200 else { throw FriendError.server(code) }
        myName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    func add(code text: String) async throws -> Friend {
        struct Added: Decodable { let friend: Friend }
        let (data, code) = try await send("v1/friends/add", body: ["code": text])
        switch code {
        case 200:
            let friend = try JSONDecoder().decode(Added.self, from: data).friend
            if !friends.contains(where: { $0.id == friend.id }) { friends.append(friend) }
            return friend
        case 404: throw FriendError.notFound
        case 400: throw FriendError.ownCode
        case 429: throw FriendError.tooMany
        default: throw FriendError.server(code)
        }
    }

    func remove(_ friend: Friend) async throws {
        let (_, code) = try await send("v1/friends/remove", body: ["id": friend.id])
        guard code == 200 else { throw FriendError.server(code) }
        friends.removeAll { $0.id == friend.id }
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

    /// Going, or can't make it (also later, to leave it).
    func answer(_ share: Share, going: Bool) async throws {
        let (_, code) = try await send("v1/shares/answer", encodable: Answer(groupId: share.id, going: going))
        guard code == 200 else { throw FriendError.server(code) }
        if !going {
            // Gone from here right away; the sync confirms it.
            store.applyShares(groups: [SyncWire.RemoteGroup(
                id: share.id, kind: share.kind.rawValue, createdBy: share.createdBy, cancelled: false,
                myStatus: "declined", members: share.members, nudgesForMe: [], myNudges: [])], rows: [])
        }
        await sync.sync()
    }

    private struct Answer: Encodable { let groupId: String; let going: Bool }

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
        _ = try? await send("v1/push/token", encodable: PushToken(token: hex, sandbox: sandbox))
    }

    private struct PushToken: Encodable { let token: String; let sandbox: Bool }

    // MARK: - Helpers

    /// "Date night · Sat, Dec 13 · 5:00 PM", for the invite.
    static func summary(_ event: SharedEvent) -> String {
        [event.title, event.whenText()].compactMap { $0 }.joined(separator: " · ")
    }

    private func send(_ path: String, body: [String: String]) async throws -> (Data, Int) {
        try await send(path, encodable: body)
    }

    private func send(_ path: String, method: String = "POST", encodable: (any Encodable)? = nil) async throws -> (Data, Int) {
        guard isAvailable, let config = sync.config else { throw FriendError.unavailable }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let encodable {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try SyncWire.makeEncoder().encode(encodable)
        }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
