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
            .onAppear {
                Chrome.applyMode(theme.mode)
                Chrome.apply()
                // On launch the window can attach just after the first appear.
                DispatchQueue.main.async { Chrome.applyMode(theme.mode) }
            }
            .onChange(of: theme.mode) {
                Chrome.applyMode(theme.mode)
                Chrome.apply()
            }
            .onChange(of: theme.light) { Chrome.apply() }
            // waitplanner://debrief: "Talk about it" on the evening big card.
            .onOpenURL { url in
                if url.host == "debrief" { AppRouter.shared.showsDebrief = true }
            }
    }
}
