import Foundation
import UIKit

/// Chat replies keep going when I leave the app (backend/src/replies.ts).
///
/// Each message gets an id. The server works on it whether or not the phone is still
/// connected. If the connection drops (the app went to the background, the phone
/// locked, a long reply timed out) this asks for the saved reply until it's there, so
/// `CaptureService.plan` just returns a bit later, and the chat applies it as usual.
/// When I leave the app with a reply still coming, it tells the server, which then
/// sends "wait. replied" when it's done; tapping that opens the chat.
@MainActor
final class ReplyWatch {
    static let shared = ReplyWatch()

    /// The replies being waited for, by id.
    private(set) var waiting: Set<String> = []
    /// Leftovers handed to a chat to pick up, so a second chat screen doesn't take them too.
    private var claimed: Set<String> = []
    /// Wakes the loops asking for saved replies (back in the app, or a push came in).
    private var nudges: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var started = false
    /// The sends themselves, so coming back to the app can stop waiting on a connection
    /// iOS may have dropped, and ask for the saved reply instead.
    private var sending: [String: Task<(Data, URLResponse), Error>] = [:]

    /// Replies still coming when the app was closed (ReplySnapshot, as JSON). See `leftovers`.
    private static let storageKey = "chatRepliesWaiting"
    /// How long to keep asking: the server keeps a reply for an hour.
    static let gaveUpAfter: TimeInterval = 30 * 60

    nonisolated init() {}

    /// At launch: watches the app leaving and coming back.
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ReplyWatch.shared.left() }
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ReplyWatch.shared.cameBack() }
        }
    }

    // MARK: - Sending

    /// Sends one chat message and gets its reply: the HTTP status and body, as
    /// POST /v1/capture answers them. `snapshot` (chat messages) is kept on the phone
    /// until the reply is in, so it can still be picked up if the app is closed meanwhile.
    func send(_ request: URLRequest, id: String, config: SyncConfig, snapshot: ReplySnapshot?) async throws -> (Int, Data) {
        waiting.insert(id)
        if let snapshot { remember(snapshot) }
        defer {
            waiting.remove(id)
            forget(id)
        }
        // A few more seconds if I leave right away, so it's sent and often answered.
        let background = ReplyBackgroundTask.begin("wait.reply")
        defer { background.end() }

        let data: Data
        let response: URLResponse
        let fetch = Task { try await URLSession.shared.data(for: request) }
        sending[id] = fetch
        do {
            (data, response) = try await fetch.value
            sending[id] = nil
        } catch let error as URLError {
            sending[id] = nil
            // Nothing reached the server: say so right away, as before.
            if Self.neverSent(error) { throw CaptureService.CaptureError.from(error) }
            return try await savedReply(id, config: config, otherwise: error)
        } catch is CancellationError {
            sending[id] = nil
            return try await savedReply(id, config: config, otherwise: URLError(.networkConnectionLost))
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 202: the server is still on it (a very long one): ask for it.
        if code == 202 { return try await savedReply(id, config: config, otherwise: URLError(.timedOut)) }
        return (code, data)
    }

    /// The phone was offline or couldn't find the server: the message never left.
    nonisolated static func neverSent(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection:
            return true
        default:
            return false
        }
    }

    /// Asks the server for this reply until it's done. Once iOS suspends the app this
    /// stops with it, and goes on as soon as the app is back (or a push wakes it).
    private func savedReply(_ id: String, config: SyncConfig, otherwise error: URLError) async throws -> (Int, Data) {
        let began = Date()
        var failures = 0
        while Date().timeIntervalSince(began) < Self.gaveUpAfter {
            do {
                switch try await Self.check(id, config: config) {
                case .done(let code, let reply):
                    return (code, reply)
                case .working:
                    failures = 0
                case .unknown:
                    // The server never got it (or forgot it): the same as failing to send.
                    throw CaptureService.CaptureError.from(error)
                }
            } catch let pollError as URLError {
                failures += 1
                // Truly offline in the app: say so, so it can be kept and sent later.
                if failures >= 4, UIApplication.shared.applicationState == .active {
                    throw CaptureService.CaptureError.from(pollError)
                }
            }
            await nextNudge(orAfter: failures == 0 ? 2 : 4)
        }
        throw CaptureService.CaptureError.failed("reply took too long")
    }

    enum Check { case working, done(Int, Data), unknown }

    /// GET /v1/capture/reply/<id>.
    nonisolated static func check(_ id: String, config: SyncConfig) async throws -> Check {
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/capture/reply/\(id)"))
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { return code == 404 ? .unknown : .working }
        return parse(data)
    }

    /// {status: "working"} or {status: "done", code, reply}: the reply as POST /v1/capture would have sent it.
    nonisolated static func parse(_ data: Data) -> Check {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = object["status"] as? String else { return .working }
        guard status == "done", let code = object["code"] as? Int, let reply = object["reply"],
              let body = try? JSONSerialization.data(withJSONObject: reply) else { return .working }
        return .done(code, body)
    }

    // MARK: - Leaving and coming back

    /// Left the app with replies still coming: the server pushes when each is done.
    private func left() {
        guard !waiting.isEmpty, let config = SyncService.shared.config else { return }
        let background = ReplyBackgroundTask.begin("wait.reply.away")
        let ids = Array(waiting)
        Task {
            for id in ids { await Self.tellAway(id, away: true, config: config) }
            background.end()
        }
    }

    /// Back in the app: no push needed for what I'm about to see, and ask again now.
    private func cameBack() {
        // The connection may be gone without the phone knowing yet: the server has it anyway.
        for fetch in sending.values { fetch.cancel() }
        nudge()
        guard !waiting.isEmpty, let config = SyncService.shared.config else { return }
        let ids = Array(waiting)
        Task { for id in ids { await Self.tellAway(id, away: false, config: config) } }
    }

    nonisolated private static func tellAway(_ id: String, away: Bool, config: SyncConfig) async {
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/capture/reply/\(id)/away"))
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["away": away])
        _ = try? await URLSession.shared.data(for: request)
    }

    /// "wait. replied" arrived (even in the background): ask for waiting replies now.
    /// Returns once none are left, or after `seconds`, for the push's few seconds of time.
    func replyArrived(within seconds: TimeInterval = 20) async {
        nudge()
        let until = Date().addingTimeInterval(seconds)
        while !waiting.isEmpty && Date() < until {
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func nudge() {
        let woken = Array(nudges.values)
        nudges.removeAll()
        for continuation in woken { continuation.resume() }
    }

    /// Waits for a nudge, or `seconds`, whichever comes first.
    private func nextNudge(orAfter seconds: Double) async {
        let key = UUID()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            nudges[key] = continuation
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                // Still waiting (no nudge came): wake just this one.
                ReplyWatch.shared.nudges.removeValue(forKey: key)?.resume()
            }
        }
    }

    // MARK: - If the app is closed while waiting

    /// Replies that were still coming when the app was closed (or iOS closed it). The
    /// server may well have them: the chat picks each up with `resume`. Handed out once.
    func leftovers() -> [ReplySnapshot] {
        let found = saved().filter { !waiting.contains($0.id) && !claimed.contains($0.id) }
        claimed.formUnion(found.map(\.id))
        // The server keeps a reply for an hour after it's done; older ones are gone.
        let fresh = found.filter { Date().timeIntervalSince($0.sentAt) < 2 * 60 * 60 }
        for old in found where !fresh.contains(old) { forget(old.id) }
        return fresh.sorted { $0.sentAt < $1.sentAt }
    }

    /// Waits for a leftover's reply, like `send` after a dropped connection.
    func resume(_ snapshot: ReplySnapshot, config: SyncConfig) async throws -> (Int, Data) {
        waiting.insert(snapshot.id)
        defer {
            waiting.remove(snapshot.id)
            claimed.remove(snapshot.id)
            forget(snapshot.id)
        }
        return try await savedReply(snapshot.id, config: config, otherwise: URLError(.networkConnectionLost))
    }

    private func saved() -> [ReplySnapshot] {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey) else { return [] }
        return (try? JSONDecoder().decode([ReplySnapshot].self, from: data)) ?? []
    }

    private func save(_ snapshots: [ReplySnapshot]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(snapshots), forKey: Self.storageKey)
    }

    private func remember(_ snapshot: ReplySnapshot) {
        save(saved().filter { $0.id != snapshot.id } + [snapshot])
    }

    private func forget(_ id: String) {
        let all = saved()
        guard all.contains(where: { $0.id == id }) else { return }
        save(all.filter { $0.id != id })
    }
}

/// What the phone needs to apply a reply after the app was closed and opened again:
/// which of my things each short ref the AI saw ("i3", "l2", "m5") stood for, by id.
/// The things themselves are looked up again, as they are now. No notes, nothing else.
struct ReplySnapshot: Codable, Equatable {
    var id: String
    /// What I wrote, as it was sent.
    var said: String
    var sentAt: Date
    var items: [String: String] = [:]
    var past: [String: String] = [:]
    var pastSearched: Int = 0
    var lists: [String: String] = [:]
    var entries: [String: String] = [:]
    var memories: [String: String] = [:]
    var habits: [String: String] = [:]
    var schedules: [String: String] = [:]

    /// ref → id, for one of the contexts.
    static func ids<T: Identifiable>(_ refs: [String: T]) -> [String: String] where T.ID == String {
        refs.mapValues(\.id)
    }

    /// ref → the thing with that id now. Gone ones are left out (the reply can't change them).
    static func find<T: Identifiable>(_ ids: [String: String], in things: [T]) -> [String: T] where T.ID == String {
        let byId = Dictionary(things.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMapValues { byId[$0] }
    }
}

/// A few seconds of background time from iOS, ended once (or when iOS says time's up).
private final class ReplyBackgroundTask: @unchecked Sendable {
    private var id = UIBackgroundTaskIdentifier.invalid

    @MainActor static func begin(_ name: String) -> ReplyBackgroundTask {
        let task = ReplyBackgroundTask()
        task.id = UIApplication.shared.beginBackgroundTask(withName: name) { task.end() }
        return task
    }

    func end() {
        DispatchQueue.main.async {
            guard self.id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(self.id)
            self.id = .invalid
        }
    }
}
