import Foundation

/// Plain-words errors for signing in and deleting, with a way to reach a person (S7).
@MainActor
enum SupportLink {
    /// The Support page (the contact form), on wait.'s own server.
    static var url: URL? {
        (SyncService.shared.config?.baseURL ?? SyncConfig.builtInHost)?.appendingPathComponent("support")
    }

    /// "You're offline, so nothing was deleted. Try again once you're connected."
    static func problem(_ error: Error, nothingHappened: String) -> String {
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .dataNotAllowed, .networkConnectionLost:
                return "You're offline, so \(nothingHappened). Try again once you're connected."
            default:
                return "wait. couldn't be reached, so \(nothingHappened). Try again in a bit, or contact support."
            }
        }
        return "Something went wrong on wait.'s side, so \(nothingHappened). Try again in a bit, or contact support."
    }
}
