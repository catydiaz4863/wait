import Foundation
import Network
import Observation

/// Online or not, live. The chat uses it to send a message it kept while offline
/// (What if #10).
@MainActor
@Observable
final class Connectivity {
    static let shared = Connectivity()

    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            // L3: shared lists say what changed while this phone was away.
            if !online { OfflineChanges.markOffline() }
            Task { @MainActor in
                let was = Connectivity.shared.isOnline
                Connectivity.shared.isOnline = online
                // Back online: friends' answers and invites done offline go now (X2).
                if online && !was { await FriendOutbox.flush() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "wait.connectivity"))
    }
}
