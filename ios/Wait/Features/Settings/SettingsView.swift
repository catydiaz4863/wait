import SwiftUI

/// Settings: everyday things up top; backup, test mode and developer tools one tap
/// deeper, so nothing that erases or disconnects is ever a stray tap away.
struct SettingsView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

    @AppStorage(ItemStore.asksBeforeMovingKey) private var asksBeforeMovingAgain = true
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue
    @AppStorage(TranscribeService.Engine.storageKey) private var voiceEngine = TranscribeService.Engine.whisper.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        MemoryView()
                    } label: {
                        Label("What wait. knows about you", systemImage: "brain")
                    }
                }
                ThemeSection()
                Section {
                    NavigationLink {
                        LocationSettingsView()
                    } label: {
                        LabeledContent {
                            Text(LocationLevel(rawValue: locationLevel)?.title ?? "")
                        } label: {
                            Label("Location", systemImage: "location")
                        }
                    }
                }
                Section {
                    Toggle("Ask before I move something again", isOn: $asksBeforeMovingAgain)
                } header: {
                    Text("Nudges")
                } footer: {
                    Text("From the third time you move something yourself, wait. asks: move it, drop it, or leave it. Off: it just moves.")
                }
                Section {
                    Picker("Voice engine", selection: $voiceEngine) {
                        ForEach(TranscribeService.Engine.allCases) { engine in
                            Text(engine.label).tag(engine.rawValue)
                        }
                    }
                } header: {
                    Text("Voice")
                } footer: {
                    Text("Whisper is best with Spanglish. Try Nova-3 if Whisper gets something wrong, and keep whichever hears you better.")
                }
                Section {
                    NavigationLink {
                        BackupSettingsView()
                    } label: {
                        LabeledContent {
                            SyncStatusText(short: true)
                        } label: {
                            Label("Backup & your data", systemImage: "icloud")
                        }
                    }
                    NavigationLink {
                        TestModeSettingsView()
                    } label: {
                        LabeledContent {
                            Text(store.isTesting ? "On" : "Off")
                                .foregroundStyle(store.isTesting ? Theme.text : Theme.secondaryText)
                        } label: {
                            Label("Test mode", systemImage: "testtube.2")
                        }
                    }
                    NavigationLink {
                        DeveloperSettingsView()
                    } label: {
                        Label("Developer", systemImage: "hammer")
                    }
                } header: {
                    Text("More")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }
}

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
                Text("Previews and tests for notifications. For building wait., not everyday use.")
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
