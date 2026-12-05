import SwiftUI

@main
struct WaitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            SpikeView()
                .environment(SpikeStore.shared)
        }
    }
}
