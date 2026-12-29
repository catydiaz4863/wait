import Foundation
import Observation
import UIKit

/// Where the backup lives. Kept in the Keychain.
struct SyncConfig: Equatable {
    var baseURL: URL
    var token: String

    private static let urlKey = "backendURL"
    private static let tokenKey = "backendToken"

    static func load() -> SyncConfig? {
        guard let urlText = Keychain.string(for: urlKey), let url = URL(string: urlText),
              let token = Keychain.string(for: tokenKey), !token.isEmpty else { return nil }
        return SyncConfig(baseURL: url, token: token)
    }

    static func save(_ config: SyncConfig?) {
        Keychain.set(config?.baseURL.absoluteString, for: urlKey)
        Keychain.set(config?.token, for: tokenKey)
    }

    /// The backend set at build time in ios/Config/Backend.xcconfig (kept out of git),
    /// so there's nothing to type in Settings. Nil when that file isn't there. With it,
    /// everyone signs in with Apple (see Account) and gets their own key.
    static var builtInHost: URL? { builtInHost(from: Bundle.main.infoDictionary ?? [:]) }

    static func builtInHost(from info: [String: Any]) -> URL? {
        guard let host = (info["WaitBackendHost"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty, !host.contains("$(") else { return nil }
        return parseURL(host)
    }

    /// Accepts "wait-backend.x.workers.dev" or a full https URL; drops a trailing "/health".
    static func parseURL(_ text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/health") { trimmed.removeLast("/health".count) }
        if !trimmed.contains("://") { trimmed = "https://" + trimmed }
        guard let url = URL(string: trimmed), let host = url.host, host.contains(".") || host == "localhost",
              url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
}

/// Keeps the cloud backup in step with the phone: pushes local changes,
/// pulls anything newer. The newest edit wins.
@MainActor
@Observable
final class SyncService {
    static let shared = SyncService(store: .shared)

    enum Status: Equatable {
        case notConfigured
        case idle
        case syncing
        case failed(String)
    }

    private(set) var status: Status
    private(set) var lastSyncedAt: Date?
    /// When backing up started failing, kept until it works again (X1). Home says so after a day.
    private(set) var failingSince: Date?
    /// The last try reached the internet but not wait. (the server is down or erroring), so
    /// Home says "wait. is having trouble, your stuff is safe" (X3).
    private(set) var serverTrouble = false
    /// The backend comes from the build (Config/Backend.xcconfig): Settings can't change it,
    /// and the key comes from signing in.
    var isBuiltIn: Bool { builtInHost != nil }
    let builtInHost: URL?
    private(set) var config: SyncConfig?

    private let store: ItemStore
    private let session: URLSession
    private let defaults: UserDefaults
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runAgain = false

    private static let cursorKey = "sync.cursor"
    private static let lastSyncedKey = "sync.lastSyncedAt"
    private static let failingKey = "sync.failingSince"

    init(store: ItemStore, session: URLSession = .shared, defaults: UserDefaults = .standard,
         builtInHost: URL? = SyncConfig.builtInHost, signedIn: Bool = Account.hasAccount) {
        self.store = store
        self.session = session
        self.defaults = defaults
        self.builtInHost = builtInHost
        var config = SyncConfig.load()
        if let builtInHost, let stored = config, stored.baseURL != builtInHost || !signedIn {
            // A key from before accounts, or for another server: sign in, then start over.
            config = nil
            SyncConfig.save(nil)
            defaults.set(0, forKey: Self.cursorKey)
            defaults.removeObject(forKey: Self.lastSyncedKey)
            store.markAllForSync()
        }
        self.config = config
        self.status = config == nil ? .notConfigured : .idle
        self.lastSyncedAt = defaults.object(forKey: Self.lastSyncedKey) as? Date
        self.failingSince = defaults.object(forKey: Self.failingKey) as? Date
    }

    /// The server revision this phone has seen. 0 = pull everything.
    private var cursor: Int {
        get { defaults.integer(forKey: Self.cursorKey) }
        set { defaults.set(newValue, forKey: Self.cursorKey) }
    }

    // MARK: - Setup

    func configure(_ newConfig: SyncConfig?) {
        let serverChanged = newConfig?.baseURL != config?.baseURL
        SyncConfig.save(newConfig)
        config = newConfig
        if serverChanged {
            // A different backup: start over and upload everything to it.
            cursor = 0
            lastSyncedAt = nil
            defaults.removeObject(forKey: Self.lastSyncedKey)
            store.markAllForSync()
        }
        status = newConfig == nil ? .notConfigured : .idle
        if newConfig != nil {
            Task { await sync() }
        }
    }

    /// Signed in with Apple: this phone's own key for the built-in backend.
    func signedIn(token: String) {
        guard let builtInHost else { return }
        configure(SyncConfig(baseURL: builtInHost, token: token))
    }

    /// Signed out (or the key stopped working): no syncing until the next sign-in.
    func signedOut() {
        debounce?.cancel()
        SyncConfig.save(nil)
        config = nil
        cursor = 0
        lastSyncedAt = nil
        defaults.removeObject(forKey: Self.lastSyncedKey)
        status = .notConfigured
        failingSince = nil
        serverTrouble = false
        defaults.removeObject(forKey: Self.failingKey)
    }

    // MARK: - Syncing

    /// After a change: waits a moment so a burst of edits goes up as one sync.
    func syncSoon() {
        guard config != nil, !store.isTesting, store.hasPendingChanges else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    /// When the app goes to the background: asks iOS for a few seconds to finish.
    func syncBeforeSuspending() {
        guard config != nil, !store.isTesting, store.hasPendingChanges else { return }
        debounce?.cancel()
        let background = BackgroundTask()
        background.id = UIApplication.shared.beginBackgroundTask(withName: "wait.sync") {
            background.end()
        }
        Task {
            await sync()
            background.end()
        }
    }

    func sync() async {
        guard let config else {
            status = .notConfigured
            return
        }
        guard !store.isTesting else { return }  // test data never goes to the backup
        if isRunning {
            runAgain = true
            return
        }
        isRunning = true
        status = .syncing
        defer { isRunning = false }

        do {
            repeat {
                runAgain = false
                try await syncOnce(config)
            } while runAgain
            lastSyncedAt = Date()
            defaults.set(lastSyncedAt, forKey: Self.lastSyncedKey)
            OfflineChanges.markOnline()
            status = .idle
            recovered(config)
        } catch SyncError.unauthorized where isBuiltIn {
            // Signed out somewhere else, or the account's gone: back to the sign-in screen.
            // What's on this phone stays, and goes up again after signing back in.
            store.markAllForSync()
            signedOut()
        } catch {
            if !Connectivity.shared.isOnline { OfflineChanges.markOffline() }
            status = .failed(Self.describe(error))
            failed(error)
        }
    }

    // MARK: - When it keeps failing (X1, X3)

    private func failed(_ error: Error) {
        if failingSince == nil {
            failingSince = Date()
            defaults.set(failingSince, forKey: Self.failingKey)
        }
        serverTrouble = Self.isServerTrouble(error, online: Connectivity.shared.isOnline)
    }

    /// Working again: if it was out for a while, the owner hears how long (backend/src/trouble.ts).
    private func recovered(_ config: SyncConfig) {
        serverTrouble = false
        guard let since = failingSince else { return }
        failingSince = nil
        defaults.removeObject(forKey: Self.failingKey)
        let minutes = Int(Date().timeIntervalSince(since) / 60)
        guard minutes >= 30 else { return }
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/trouble"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["minutes": minutes, "what": "backup"])
        let session = self.session
        Task { _ = try? await session.data(for: request) }
    }

    /// The phone is online but wait. didn't answer properly: the server's side, not the signal.
    nonisolated static func isServerTrouble(_ error: Error, online: Bool) -> Bool {
        switch error {
        case SyncError.server(let code): return code >= 500
        case SyncError.notFound, is DecodingError: return true
        case let url as URLError:
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff: return false
            default: return online
            }
        default: return false
        }
    }

    /// Backing up hasn't worked for over a day (X1): when it last did, for Home's line.
    var failingForADay: Date? {
        guard let failingSince, Date().timeIntervalSince(failingSince) > 24 * 3600 else { return nil }
        return lastSyncedAt ?? failingSince
    }

    /// Pushes everything pending (in batches) and pulls what's new.
    private func syncOnce(_ config: SyncConfig) async throws {
        while true {
            let pending = store.pendingChanges()
            let sent = cursor
            let response = try await post(SyncWire.request(since: sent, pending: pending), config: config)
            // Switched to test mode while this was in flight: don't apply it to the test data.
            guard !store.isTesting else { return }

            if response.cursor < sent {
                // The backup was reset or replaced: upload everything again.
                cursor = 0
                store.markAllForSync()
                continue
            }

            store.applyRemote(
                items: response.items, events: response.events, lists: response.lists, entries: response.entries,
                memories: response.memories, habits: response.habits, habitChecks: response.habitChecks,
                schedules: response.schedules, circles: response.circles, links: response.links)
            if let shares = response.shares {
                if OfflineChanges.wasOffline() {
                    // L3: back from offline: say on each list what the others changed meanwhile.
                    let mine = Set(pending.sharedEntries.map(\.id))
                    OfflineChanges.add(OfflineChanges.changed(rows: shares.rows, mine: mine, shares: store.shares))
                }
                store.applyShares(groups: shares.groups, rows: shares.rows)
            }
            store.markSynced(pending)
            cursor = response.cursor

            if !pending.wasFull { return }
        }
    }

    private func post(_ request: SyncWire.Request, config: SyncConfig) async throws -> SyncWire.Response {
        var urlRequest = URLRequest(url: config.baseURL.appendingPathComponent("v1/sync"))
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 20
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        // Which phone this is, so my other phones hear about the change and this one doesn't (N6).
        if let pushToken = Friends.lastPushToken {
            urlRequest.setValue(pushToken, forHTTPHeaderField: "X-Wait-Push-Token")
        }
        urlRequest.httpBody = try SyncWire.makeEncoder().encode(request)

        let (data, response) = try await session.data(for: urlRequest)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200:
            return try SyncWire.makeDecoder().decode(SyncWire.Response.self, from: data)
        case 401:
            throw SyncError.unauthorized
        case 404:
            throw SyncError.notFound
        default:
            throw SyncError.server(code)
        }
    }

    enum SyncError: Error {
        case unauthorized
        case notFound
        case server(Int)
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case SyncError.unauthorized:
            return "The backend didn't accept the token."
        case SyncError.notFound:
            return "No sync endpoint at that address. Is the backend deployed?"
        case SyncError.server(let code):
            return "The backend had a problem (\(code))."
        case is DecodingError:
            return "The backend sent something unexpected."
        case let urlError as URLError where urlError.code == .notConnectedToInternet:
            return "Offline. Will sync when you're back."
        default:
            return error.localizedDescription
        }
    }
}

/// Holds a background task id so both the expiry handler and the sync can end it.
private final class BackgroundTask: @unchecked Sendable {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        DispatchQueue.main.async {
            guard self.id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(self.id)
            self.id = .invalid
        }
    }
}
