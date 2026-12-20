import SwiftUI
import UIKit
import CoreLocation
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

/// "Location is off, so My places can't check you in · Turn on": on Home, only while
/// I have tagged places and My places on, but iOS no longer allows "Always".
struct LocationOffLine: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isOff = false

    var body: some View {
        Group {
            if isOff {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "location.slash")
                            .foregroundStyle(Theme.warning)
                        Text("Location is off, so My places can't check you in or show your lists.")
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Turn on") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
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
        .onAppear(perform: check)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { check() }
        }
    }

    private func check() {
        let wanted = LocationLevel.current == .myPlaces && !MyPlaces.load().isEmpty
        withAnimation { isOff = wanted && !PlaceWatcher.shared.hasAlways }
        // Back on: start watching again.
        if wanted && PlaceWatcher.shared.hasAlways { PlaceWatcher.shared.refresh() }
    }
}
