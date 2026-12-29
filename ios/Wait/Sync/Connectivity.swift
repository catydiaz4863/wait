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
            Task { @MainActor in Connectivity.shared.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "wait.connectivity"))
    }
}
