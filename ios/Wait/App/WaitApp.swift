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

/// The app in the theme picked in Settings → Appearance. wait. is light-only.
private struct ThemedRoot: View {
    private let theme = ThemeSettings.shared

    var body: some View {
        RootView()
            .environment(ItemStore.shared)
            .environment(SyncService.shared)
            .preferredColorScheme(.light)
            .onAppear { Chrome.apply() }
            .onChange(of: theme.tokens) { Chrome.apply() }
    }
}
