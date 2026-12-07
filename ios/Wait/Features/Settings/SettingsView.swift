import SwiftUI

/// Cloud backup, export, and the developer lab.
struct SettingsView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var tokenText = ""
    @State private var formError: String?
    @State private var exportURL: URL?
    @State private var showsLab = false
    @State private var confirmsDisconnect = false
    @State private var confirmsErase = false
    @State private var confirmsEraseAgain = false
    @State private var filledSample = false
    @AppStorage(ItemStore.asksBeforeMovingKey) private var asksBeforeMovingAgain = true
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
                    Toggle("Ask before I move something again", isOn: $asksBeforeMovingAgain)
                } header: {
                    Text("Nudges")
                } footer: {
                    Text("From the third time you move something yourself, wait. asks: move it, drop it, or leave it. Off: it just moves.")
                }
                backupSection
                dataSection
                voiceSection
                testSection
                developerSection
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
        .onAppear {
            urlText = sync.config?.baseURL.absoluteString ?? ""
            tokenText = sync.config?.token ?? ""
            exportURL = try? store.writeExportFile()
        }
        .sheet(isPresented: $showsLab) {
            SpikeView()
                .environment(SpikeStore.shared)
        }
    }

    // MARK: - Sections

    private var backupSection: some View {
        Section {
            TextField("https://wait-backend….workers.dev", text: $urlText)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Token", text: $tokenText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if let formError {
                Text(formError)
                    .font(.footnote)
                    .foregroundStyle(Theme.error)
            }

            Button(sync.config == nil ? "Connect & back up" : "Save & sync") {
                save()
            }
            .disabled(urlText.isEmpty || tokenText.isEmpty)

            if sync.config != nil {
                HStack {
                    statusLabel
                    Spacer()
                    Button("Sync now") {
                        Task { await sync.sync() }
                    }
                    .disabled(sync.status == .syncing)
                }
                Button("Disconnect", role: .destructive) {
                    confirmsDisconnect = true
                }
                .confirmationDialog(
                    "Stop backing up?", isPresented: $confirmsDisconnect, titleVisibility: .visible
                ) {
                    Button("Disconnect", role: .destructive) {
                        sync.configure(nil)
                        urlText = ""
                        tokenText = ""
                    }
                } message: {
                    Text("Your stuff stays on this phone and in the backup. It just stops syncing.")
                }
            }
        } header: {
            Text("Cloud backup")
        } footer: {
            Text("Your own Cloudflare backend. Everything on this phone is copied there, so deleting the app doesn't lose anything.")
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        if store.isTesting {
            Text("Paused in test mode").foregroundStyle(Theme.secondaryText)
        } else {
            syncStatusLabel
        }
    }

    @ViewBuilder
    private var syncStatusLabel: some View {
        switch sync.status {
        case .notConfigured:
            Text("Not connected").foregroundStyle(Theme.secondaryText)
        case .syncing:
            HStack(spacing: 6) {
                ProgressView()
                Text("Syncing…")
            }
            .foregroundStyle(Theme.secondaryText)
        case .idle:
            if let last = sync.lastSyncedAt {
                Text("Backed up \(last.formatted(.relative(presentation: .named)))")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Text("Not synced yet").foregroundStyle(Theme.secondaryText)
            }
        case .failed(let message):
            Text(message).foregroundStyle(Theme.error)
        }
    }

    private var dataSection: some View {
        Section {
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Export my data", systemImage: "square.and.arrow.up")
                }
            }
        } header: {
            Text("Your data")
        } footer: {
            Text("A JSON file with every item and its history.")
        }
    }

    private var voiceSection: some View {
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
    }

    private var testSection: some View {
        Section {
            Toggle("Test mode", isOn: Binding(
                get: { store.isTesting },
                set: { on in
                    store.useTestMode(on)
                    filledSample = false
                    Haptics.tap()
                }))
                .disabled(sync.status == .syncing)

            if store.isTesting {
                Button {
                    TestData.fill(store)
                    filledSample = true
                    Haptics.success()
                } label: {
                    Label(filledSample ? "Added. Tap again for more" : "Add sample stuff", systemImage: "wand.and.stars")
                }
                Button(role: .destructive) {
                    confirmsErase = true
                } label: {
                    Label("Erase test data", systemImage: "trash")
                }
            } else {
                Button(role: .destructive) {
                    confirmsErase = true
                } label: {
                    Label("Erase all my data…", systemImage: "trash")
                }
            }
        } header: {
            Text("Test mode")
        } footer: {
            Text(store.isTesting
                 ? "You're in test mode: a separate, empty-to-start copy of wait. Nothing here is backed up or sends reminders. Your real plans are safe and come back when you turn this off."
                 : "Test mode is a separate copy of wait. for trying things out. Your real plans stay as they are and keep their reminders and backup.")
        }
        .confirmationDialog(
            store.isTesting ? "Erase all test data?" : "Erase all your data?",
            isPresented: $confirmsErase, titleVisibility: .visible
        ) {
            Button(store.isTesting ? "Erase test data" : "Erase everything", role: .destructive) {
                if store.isTesting {
                    store.eraseEverything()
                    filledSample = false
                    Haptics.success()
                } else {
                    confirmsEraseAgain = true
                }
            }
        } message: {
            Text(store.isTesting
                 ? "Everything in test mode goes. Your real data isn't touched."
                 : "Every plan, to-do, list, habit and memory, on this phone and in your backup. Export your data first if you might want it.")
        }
        .alert("Really start fresh?", isPresented: $confirmsEraseAgain) {
            Button("Erase everything", role: .destructive) {
                store.eraseEverything()
                Haptics.success()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone from the app.")
        }
    }

    private var developerSection: some View {
        Section("Developer") {
            Button {
                showsLab = true
            } label: {
                Label("Notification lab", systemImage: "flask")
            }
        }
    }

    // MARK: - Actions

    private func save() {
        guard let url = SyncConfig.parseURL(urlText) else {
            formError = "That doesn't look like a web address."
            return
        }
        let token = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count >= 32 else {
            formError = "The token should be the 64-character one you made with openssl."
            return
        }
        formError = nil
        urlText = url.absoluteString
        sync.configure(SyncConfig(baseURL: url, token: token))
    }
}
