import SwiftUI
import UIKit
import UserNotifications

/// M1 spike screen: send test check-ins, answer them from the notification,
/// and see the evidence of how each action was handled.
struct SpikeView: View {
    @Environment(SpikeStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var permission: UNAuthorizationStatus = .notDetermined
    @State private var delay = 5
    @State private var queued: [QueuedNotification] = []

    private struct QueuedNotification: Identifiable {
        let id: String
        let title: String
        let date: Date?
    }

    var body: some View {
        NavigationStack {
            List {
                header
                permissionSection
                dailyLoopSection
                itemsSection
                logSection
                resetSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
        }
        .tint(Theme.primary)
        .task {
            await refreshPermission()
            await loadQueue()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            store.reload()
            Task { await refreshPermission() }
        }
    }

    // MARK: - Sections

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("wait.")
                    .font(Theme.wordmark(size: 44))
                    .foregroundStyle(Theme.primary)
                Text("M1 · notification test")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var permissionSection: some View {
        Section {
            switch permission {
            case .authorized, .provisional, .ephemeral:
                Label("Notifications are on", systemImage: "checkmark.circle.fill")
            case .denied:
                VStack(alignment: .leading, spacing: 6) {
                    Label("Notifications are off", systemImage: "bell.slash")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            default:
                Button("Allow notifications") {
                    Task {
                        _ = await NotificationManager.shared.requestPermission()
                        await refreshPermission()
                    }
                }
            }
        }
        .listRowBackground(Theme.surface)
    }

    private var dailyLoopSection: some View {
        Section {
            Button("Preview today's brief (in 5s)") {
                NotificationScheduler.shared.sendPreview(.brief, items: ItemStore.shared.items)
                Haptics.light()
            }
            Button("Preview tonight's sweep (in 5s)") {
                NotificationScheduler.shared.sendPreview(.sweep, items: ItemStore.shared.items)
                Haptics.light()
            }
            Button("Preview next spaced check-in (in 5s)") {
                NotificationScheduler.shared.sendPreview(.resurface, items: ItemStore.shared.items)
                Haptics.light()
            }
            Button("Refresh queue") {
                Task { await loadQueue() }
            }
            if queued.isEmpty {
                Text("Nothing queued.")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                ForEach(queued.prefix(15)) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                        if let date = entry.date {
                            Text(date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
        } header: {
            Text("Daily loop")
        } footer: {
            Text("\(queued.count) notifications queued for the next 7 days (showing up to 15).")
        }
        .listRowBackground(Theme.surface)
    }

    private func loadQueue() async {
        let requests = await NotificationScheduler.shared.pending()
        queued = requests
            .map { request in
                QueuedNotification(
                    id: request.identifier,
                    title: request.content.title,
                    date: (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate())
            }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    private var itemsSection: some View {
        Section {
            Stepper("Ping after \(delay)s", value: $delay, in: 3...60)
            ForEach(store.items) { item in
                ItemRow(item: item) {
                    store.reopen(item)
                    NotificationManager.shared.scheduleCheckIn(for: item, in: TimeInterval(delay))
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
            Button("Add test item") { store.addSample() }
        } header: {
            Text("Test items")
        } footer: {
            Text("Tap Ping, then lock your phone or close the app. When the notification arrives, long-press it and pick an action.")
        }
        .listRowBackground(Theme.surface)
    }

    private var logSection: some View {
        Section {
            if store.log.isEmpty {
                Text("Nothing handled yet.")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                ForEach(Array(store.log.reversed())) { entry in
                    LogRow(entry: entry)
                }
            }
        } header: {
            Text("What happened")
        }
        .listRowBackground(Theme.surface)
    }

    private var resetSection: some View {
        Section {
            Button("Reset everything", role: .destructive) {
                NotificationManager.shared.cancelAll()
                store.reset()
                // Put the real daily loop back after clearing everything.
                NotificationScheduler.shared.reschedule(items: ItemStore.shared.items)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private func refreshPermission() async {
        permission = await NotificationManager.shared.authorizationStatus()
    }
}

// MARK: - Rows

private struct ItemRow: View {
    let item: SpikeItem
    let onPing: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .strikethrough(item.status != .open)
                HStack(spacing: 6) {
                    StatusPill(status: item.status)
                    if let next = item.nextCheckAt {
                        Text("back at \(next.formatted(date: .omitted, time: .shortened))")
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                if let note = item.note, !note.isEmpty {
                    Text("“\(note)”")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer()
            Button("Ping", action: onPing)
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onPrimary)
        }
        .padding(.vertical, 2)
    }
}

private struct StatusPill: View {
    let status: SpikeItem.Status

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Theme.primarySoft, in: Capsule())
            .foregroundStyle(Theme.text)
    }

    private var label: String {
        switch status {
        case .open: return "open"
        case .done: return "done ✓"
        case .dropped: return "dropped"
        }
    }
}

private struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(entry.action) · \(entry.itemTitle)")
            Text(details)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var details: String {
        let time = entry.date.formatted(date: .omitted, time: .standard)
        let since = String(format: "%.1fs after launch", entry.secondsSinceLaunch)
        let cold = entry.looksLikeColdLaunch ? " · app was closed ✓" : ""
        return "\(time) · \(entry.appState) · \(since)\(cold)"
    }
}
