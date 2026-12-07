import Observation

/// Screens something outside the views can ask to open (a notification button).
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    /// "🎙 Talk about it" on the evening notification, or the Home card.
    var showsDebrief = false

    nonisolated init() {}
}
