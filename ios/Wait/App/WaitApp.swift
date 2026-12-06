import SwiftUI

@main
struct WaitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ThemedRoot()
        }
    }
}

/// The app in the Light / Dark mode picked in Settings → Look.
private struct ThemedRoot: View {
    private let theme = ThemeSettings.shared

    var body: some View {
        RootView()
            .environment(ItemStore.shared)
            .environment(SyncService.shared)
            .preferredColorScheme(theme.appearance.scheme)
    }
}
