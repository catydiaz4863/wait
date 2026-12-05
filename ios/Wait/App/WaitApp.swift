import SwiftUI

@main
struct WaitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            AgendaView()
                .environment(ItemStore.shared)
                .environment(SyncService.shared)
        }
    }
}
