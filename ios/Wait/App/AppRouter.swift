import Observation

/// Requests from outside the app's own screens (Siri, Shortcuts, the Action Button)
/// for the views to act on.
@Observable
final class AppRouter {
    static let shared = AppRouter()

    /// Open the chat this way. Home presents it and clears this.
    var capture: CaptureView.Start?
    /// Switch to the Home tab. RootView clears this.
    var showsHome = false

    func openCapture(_ start: CaptureView.Start) {
        showsHome = true
        capture = start
    }
}
