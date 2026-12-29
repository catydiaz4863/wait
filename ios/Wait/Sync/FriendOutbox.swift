import Foundation

/// Things for friends done while offline (X2): accepting or declining a request, saying
/// yes or no to an invite or a plan, voting, inviting someone to a list. Instead of failing,
/// they wait on this phone and go by themselves as soon as it's back online (or when wait.
/// opens), in the order they were done. Anything else for friends still says it couldn't.
@MainActor
enum FriendOutbox {
    /// Shown where the action was: it didn't fail, it's waiting.
    struct Queued: LocalizedError {
        var errorDescription: String? { "You're offline, so this waits on your phone. It goes as soon as you're back online." }
    }

    struct Waiting: Codable, Equatable {
        let path: String
        let body: Data
        let at: Date
    }

    /// Only these wait; they're safe to send late, and sending one twice does no harm.
    static let paths: Set<String> = [
        "v1/friends/accept", "v1/friends/decline", "v1/shares/answer", "v1/shares/invite",
        "v1/plans/rsvp", "v1/plans/vote", "v1/asks/answer",
    ]

    private static let key = "friendOutbox"
    /// After a week, a waiting answer is too old to send.
    private static let keepFor: TimeInterval = 7 * 24 * 3600
    private static var flushing = false

    /// No connection at all (not a slow or broken server).
    static func isOffline(_ error: Error) -> Bool {
        guard let url = error as? URLError else { return false }
        switch url.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .timedOut:
            return true
        default:
            return false
        }
    }

    /// Keeps it for later when it's one that waits; then throws `Queued`. Otherwise rethrows.
    static func hold(_ path: String, body: Data?, after error: Error) throws -> Never {
        guard paths.contains(path), isOffline(error), let body else { throw error }
        var all = saved.filter { !($0.path == path && $0.body == body) }
        all.append(Waiting(path: path, body: body, at: Date()))
        save(all)
        throw Queued()
    }

    /// Sends what's waiting, oldest first. Stops at the first one that still can't go.
    static func flush() async {
        guard !flushing, let config = SyncService.shared.config else { return }
        let waiting = saved.filter { Date().timeIntervalSince($0.at) < keepFor }
        guard !waiting.isEmpty else {
            if !saved.isEmpty { save([]) }
            return
        }
        flushing = true
        defer { flushing = false }
        var left = waiting
        for item in waiting {
            var request = URLRequest(url: config.baseURL.appendingPathComponent(item.path))
            request.httpMethod = "POST"
            request.timeoutInterval = 20
            request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = item.body
            do {
                _ = try await URLSession.shared.data(for: request)
                // Sent (a refusal, like a request that's gone, won't change by waiting).
                left.removeAll { $0 == item }
            } catch {
                break
            }
        }
        save(left)
        if left.count < waiting.count {
            await Friends.shared.load()
            await SharedPlans.shared.load()
            await SyncService.shared.sync()
        }
    }

    static func forget() { save([]) }

    private static var saved: [Waiting] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Waiting].self, from: data)) ?? []
    }

    private static func save(_ list: [Waiting]) {
        if list.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
        }
    }
}
