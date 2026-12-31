import Foundation
import Observation

/// The bell's history from the server (GET /v1/activity): the last 30 days, newest first.
/// An older server has none; then the inbox shows its 2-day news instead.
@MainActor
@Observable
final class ActivityFeed {
    static let shared = ActivityFeed()

    private(set) var items: [ActivityItem] = []
    /// The server answered with a history at least once since launch (or sign-in).
    private(set) var hasLoaded = false

    private var isAvailable: Bool {
        let sync = SyncService.shared
        return !ItemStore.shared.isTesting && sync.config != nil && sync.isBuiltIn
    }

    func load() async {
        guard isAvailable, let config = SyncService.shared.config else { return }
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/activity"))
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        struct Response: Decodable { let items: [ActivityItem] }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return }
        if items != decoded.items { items = decoded.items }
        if !hasLoaded { hasLoaded = true }
    }

    func signedOut() {
        items = []
        hasLoaded = false
    }
}
