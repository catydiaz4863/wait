import SwiftUI
import UIKit
import UserNotifications

/// "Notifications are off, so reminders can't reach you · Turn on": on Home and in
/// Settings → Alerts, only while iOS has wait.'s notifications turned off. Gone once
/// they're on again (checked whenever the app comes back).
struct NotificationsOffLine: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isOff = false

    var body: some View {
        Group {
            if isOff {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "bell.slash")
                            .foregroundStyle(Theme.warning)
                        Text("Notifications are off, so reminders can't reach you.")
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Turn on") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                    .listRowBackground(Theme.surface)
                }
            }
        }
        .task { await check() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await check() } }
        }
    }

    private func check() async {
        let status = await NotificationManager.shared.authorizationStatus()
        withAnimation { isOff = status == .denied }
    }
}
