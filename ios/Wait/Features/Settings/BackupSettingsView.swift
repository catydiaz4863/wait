import SwiftUI

/// Settings → Backup & your data: the cloud backup, export, and (at the very
/// bottom, asking twice) erasing everything.
struct BackupSettingsView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync

    @State private var urlText = ""
    @State private var tokenText = ""
    @State private var formError: String?
    @State private var exportURL: URL?
    @State private var showsConnection = false
    @State private var confirmsDisconnect = false
    @State private var confirmsErase = false
    @State private var confirmsEraseAgain = false

    var body: some View {
        Form {
            Section {
                HStack {
                    SyncStatusText()
                    Spacer()
                    if sync.config != nil && !store.isTesting {
                        Button("Sync now") {
                            Task { await sync.sync() }
                        }
                        .disabled(sync.status == .syncing)
                    }
                }
                if let config = sync.config {
                    // What the app is actually using, to compare when something's off.
                    LabeledContent("Address") {
                        Text(config.baseURL.absoluteString.replacingOccurrences(of: "https://", with: ""))
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    }
                } else if !sync.isBuiltIn {
                    connectionFields
                }
            } header: {
                Text("Cloud backup")
            } footer: {
                Text(backupFooter)
            }

            // Changing a hand-entered connection: folded away so it's never a stray tap.
            if sync.config != nil && !sync.isBuiltIn {
                Section {
                    DisclosureGroup("Change connection", isExpanded: $showsConnection) {
                        connectionFields
                        Button("Disconnect", role: .destructive) {
                            confirmsDisconnect = true
                        }
                            .confirmationDialog("Stop backing up?", isPresented: $confirmsDisconnect, titleVisibility: .visible) {
                                Button("Disconnect", role: .destructive) {
                                    sync.configure(nil)
                                    urlText = ""
                                    tokenText = ""
                                    showsConnection = false
                                }
                            } message: {
                                Text("Your stuff stays on this phone and in the backup. It just stops syncing.")
                            }
                    }
                }
            }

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

            if !store.isTesting {
                Section {
                    Button(role: .destructive) {
                        confirmsErase = true
                    } label: {
                        Label("Erase all my data…", systemImage: "trash")
                    }
                        .confirmationDialog("Erase all your data?", isPresented: $confirmsErase, titleVisibility: .visible) {
                            Button("Erase everything", role: .destructive) { confirmsEraseAgain = true }
                        } message: {
                            Text("Every plan, to-do, list, habit and memory, on this phone and in your backup. Export your data first if you might want it.")
                        }
                } header: {
                    Text("Start fresh")
                } footer: {
                    Text("Deletes every plan, to-do, list, habit and memory, here and in your backup. Asks twice.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Backup & your data")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            urlText = sync.config?.baseURL.absoluteString ?? ""
            tokenText = sync.config?.token ?? ""
            exportURL = try? store.writeExportFile()
        }
        .alert("Really start fresh?", isPresented: $confirmsEraseAgain) {
            Button("Erase everything", role: .destructive) {
                store.eraseEverything()
                exportURL = try? store.writeExportFile()
                Haptics.success()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone from the app.")
        }
    }

    private var backupFooter: String {
        if sync.isBuiltIn {
            return "Backed up to your account. Everything on this phone is copied there, so deleting the app or getting a new phone doesn't lose anything."
        }
        return "Your own Cloudflare backend. Everything on this phone is copied there, so deleting the app doesn't lose anything."
    }

    @ViewBuilder
    private var connectionFields: some View {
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
    }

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
        showsConnection = false
    }
}
