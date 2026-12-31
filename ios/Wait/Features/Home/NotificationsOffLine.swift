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
/// I have tagged places and My places on, but iOS no longer allows "Always". When it's set
/// to "While using the app", it says that check-ins need Always instead (P1).
struct LocationOffLine: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isOff = false
    @State private var onlyWhileUsing = false

    var body: some View {
        Group {
            if isOff {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "location.slash")
                            .foregroundStyle(Theme.warning)
                        Text(onlyWhileUsing
                             ? "Location is set to “While using the app”. Check-ins at your places need “Always”."
                             : "Location is off, so My places can't check you in or show your lists.")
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
        withAnimation {
            isOff = wanted && !PlaceWatcher.shared.hasAlways
            onlyWhileUsing = PlaceWatcher.shared.status == .authorizedWhenInUse
        }
        // Back on: start watching again.
        if wanted && PlaceWatcher.shared.hasAlways { PlaceWatcher.shared.refresh() }
    }
}

/// "wait. is having trouble right now. Your stuff is safe on this phone": on Home while
/// the server isn't answering (X3), or once backing up hasn't worked for a day (X1). Gone
/// as soon as a backup goes through. The owner is told on their own (backend/src/trouble.ts).
struct BackupTroubleLine: View {
    @State private var sync = SyncService.shared

    var body: some View {
        if let text {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "icloud.slash")
                            .foregroundStyle(Theme.warning)
                        Text(text)
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 16) {
                        Button("Try again") { Task { await sync.sync() } }
                        if let support = SupportLink.url {
                            Link("Contact support", destination: support)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    .padding(.leading, 30)
                }
                .padding(.vertical, 2)
                .listRowBackground(Theme.surface)
            }
        }
    }

    private var text: String? {
        guard sync.config != nil, !ItemStore.shared.isTesting else { return nil }
        if let since = sync.failingForADay {
            let when = since.formatted(.relative(presentation: .named))
            return "wait. hasn't backed up since \(when). Your stuff is safe on this phone, and it keeps trying."
        }
        if sync.serverTrouble, case .failed = sync.status {
            return "wait. is having trouble right now. Your stuff is safe on this phone, and it'll catch up by itself."
        }
        return nil
    }
}
