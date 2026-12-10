import Observation

/// Screens something outside the views can ask to open (a notification button).
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    /// "🎙 Talk about it" on the evening notification, or the Home card.
    var showsDebrief = false
    /// "I'm up" on a wake-up alarm, or a check-in notification tapped.
    var showsWakeChat = false
    /// "Wake me up ⏰" on the night-before ask: the wake-up it just set, to adjust.
    var wakeSetupItemId: String?
    /// The chat, opened from the bar on any tab or list (see ChatBar).
    var capture: CaptureRequest?

    nonisolated init() {}
}
