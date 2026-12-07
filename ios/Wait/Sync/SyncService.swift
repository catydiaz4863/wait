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
    private(set) var config: SyncConfig?

    private let store: ItemStore
    private let session: URLSession
    private let defaults: UserDefaults
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runAgain = false

    private static let cursorKey = "sync.cursor"
    private static let lastSyncedKey = "sync.lastSyncedAt"

    init(store: ItemStore, session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.store = store
        self.session = session
        self.defaults = defaults
        let config = SyncConfig.load()
        self.config = config
        self.status = config == nil ? .notConfigured : .idle
        self.lastSyncedAt = defaults.object(forKey: Self.lastSyncedKey) as? Date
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
            status = .idle
        } catch {
            status = .failed(Self.describe(error))
        }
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
                memories: response.memories, habits: response.habits, habitChecks: response.habitChecks)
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
            return "The token doesn't match the backend's API_TOKEN."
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
