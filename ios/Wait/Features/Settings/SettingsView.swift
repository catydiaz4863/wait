import SwiftUI

/// "Backed up 2 min ago", "Syncing…", "Paused in test mode"…
struct SyncStatusText: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    /// One or two words, for the Settings row.
    var short = false

    var body: some View {
        if store.isTesting {
            Text(short ? "Paused" : "Paused in test mode").foregroundStyle(Theme.secondaryText)
        } else {
            switch sync.status {
            case .notConfigured:
                Text(short ? "Off" : "Not connected").foregroundStyle(Theme.secondaryText)
            case .syncing:
                HStack(spacing: 6) {
                    ProgressView()
                    if !short { Text("Syncing…") }
                }
                .foregroundStyle(Theme.secondaryText)
            case .idle:
                if let last = sync.lastSyncedAt {
                    Text(short ? "On" : "Backed up \(last.formatted(.relative(presentation: .named)))")
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    Text(short ? "On" : "Not synced yet").foregroundStyle(Theme.secondaryText)
                }
            case .failed(let message):
                Text(short ? "Problem" : message).foregroundStyle(Theme.error)
            }
        }
    }
}

/// The notification lab, out of the way.
struct DeveloperSettingsView: View {
    @State private var showsLab = false

    var body: some View {
        Form {
            Section {
                Button {
                    showsLab = true
                } label: {
                    Label("Notification lab", systemImage: "flask")
                }
            } footer: {
                Text(brand: "Previews and tests for notifications. For building wait., not everyday use.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Developer")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsLab) {
            SpikeView()
                .environment(SpikeStore.shared)
        }
    }
}
