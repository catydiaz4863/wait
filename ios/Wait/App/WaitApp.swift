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

/// The app in the theme and Light / Dark / Auto mode picked in Settings → Appearance.
private struct ThemedRoot: View {
    private let theme = ThemeSettings.shared

    var body: some View {
        RootView()
            .environment(ItemStore.shared)
            .environment(SyncService.shared)
            .preferredColorScheme(theme.mode.scheme)
            .onAppear { Chrome.apply() }
            .onChange(of: theme.light) { Chrome.apply() }
    }
}
