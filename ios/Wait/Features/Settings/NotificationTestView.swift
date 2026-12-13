import SwiftUI
import UIKit
import UserNotifications

/// What iPhone says about wait.'s notifications, in plain words, and what to fix. Pure, so
/// it's tested; built from `UNNotificationSettings` in the view.
struct NotificationHealth: Equatable {
    enum Permission { case allowed, quiet, off, notAsked }

    var permission: Permission
    var sounds: Bool
    var banners: Bool
    var lockScreen: Bool
    var scheduledSummary: Bool
    var timeSensitive: Bool

    struct Row: Equatable {
        let title: String
        let value: String
        let isOK: Bool
    }

    var rows: [Row] {
        [
            Row(title: "Notifications", value: permissionText, isOK: permission == .allowed),
            Row(title: "Sounds", value: sounds ? "On" : "Off", isOK: sounds),
            Row(title: "Banners", value: banners ? "On" : "Off", isOK: banners),
            Row(title: "Lock screen", value: lockScreen ? "On" : "Off", isOK: lockScreen),
            Row(title: "Scheduled Summary", value: scheduledSummary ? "On" : "Off", isOK: !scheduledSummary),
            Row(title: "Time Sensitive", value: timeSensitive ? "Allowed" : "Not allowed", isOK: timeSensitive),
        ]
    }

    /// What to change in iPhone Settings, most important first. Empty when all is well.
    var fixes: [String] {
        var fixes: [String] = []
        switch permission {
        case .off: fixes.append("Notifications are off for wait. Turn on Allow Notifications.")
        case .quiet: fixes.append("wait. is set to Deliver Quietly, so nothing makes a sound. Turn on Sounds and Banners.")
        case .notAsked: fixes.append("wait. hasn't asked to send notifications yet. Open the app's Home once.")
        case .allowed: break
        }
        if permission == .allowed && !sounds { fixes.append("Sounds are off for wait. Turn on Sounds.") }
        if scheduledSummary { fixes.append("wait. is in Scheduled Summary, so notifications wait and come in silently. Turn Scheduled Summary off for wait.") }
        if permission == .allowed && !banners && !lockScreen { fixes.append("Banners and the lock screen are off, so notifications only go to Notification Center.") }
        return fixes
    }

    private var permissionText: String {
        switch permission {
        case .allowed: return "Allowed"
        case .quiet: return "Delivered quietly"
        case .off: return "Off"
        case .notAsked: return "Not asked yet"
        }
    }
}

extension NotificationHealth {
    init(_ settings: UNNotificationSettings) {
        let permission: Permission
        switch settings.authorizationStatus {
        case .authorized, .ephemeral: permission = .allowed
        case .provisional: permission = .quiet
        case .denied: permission = .off
        default: permission = .notAsked
        }
        self.init(
            permission: permission,
            sounds: settings.soundSetting == .enabled,
            banners: settings.alertSetting == .enabled,
            lockScreen: settings.lockScreenSetting == .enabled,
            scheduledSummary: settings.scheduledDeliverySetting == .enabled,
            timeSensitive: settings.timeSensitiveSetting == .enabled)
    }
}

/// Settings → Notifications → Test notifications: send one, and see what iPhone says.
struct NotificationTestView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var health: NotificationHealth?
    @State private var sentAt: Date?

    static let delay: TimeInterval = 5

    var body: some View {
        List {
            Section {
                Button {
                    Task { await sendTest() }
                } label: {
                    Label("Send a test", systemImage: "bell.and.waves.left.and.right")
                }
                if sentAt != nil {
                    Text("Coming in 5 seconds. Lock your phone to hear it like a real one.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            } footer: {
                Text("With silent mode on (🔕 next to the time), iPhone only vibrates.")
            }

            if let health {
                Section("What iPhone says") {
                    ForEach(health.rows, id: \.title) { row in
                        LabeledContent {
                            HStack(spacing: 6) {
                                Text(row.value)
                                Image(systemName: row.isOK ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                    .foregroundStyle(row.isOK ? Theme.success : Theme.warning)
                                    .accessibilityHidden(true)
                            }
                        } label: {
                            Text(row.title)
                        }
                    }
                }

                if !health.fixes.isEmpty {
                    Section {
                        ForEach(health.fixes, id: \.self) { fix in
                            Text(fix)
                        }
                        Button("Open iPhone Settings for wait.") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    } header: {
                        Text("To fix")
                    }
                } else {
                    Section {
                        Text("Everything looks right. If the test is still silent, tell us: that's a bug.")
                    }
                }
            }
        }
        .navigationTitle("Test notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        // Back from iPhone Settings: show what changed.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
    }

    private func refresh() async {
        health = NotificationHealth(await UNUserNotificationCenter.current().notificationSettings())
    }

    private func sendTest() async {
        let content = UNMutableNotificationContent()
        content.title = "wait. test 🔔"
        content.body = "If you heard this, sounds work."
        content.sound = .default
        content.interruptionLevel = .active
        let request = UNNotificationRequest(
            identifier: "lab.test",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: Self.delay, repeats: false))
        try? await UNUserNotificationCenter.current().add(request)
        sentAt = Date()
        Haptics.light()
    }
}
