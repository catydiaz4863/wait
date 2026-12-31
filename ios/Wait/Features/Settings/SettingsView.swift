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
    @State private var account = Account.shared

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
            if account.isOwner {
                UpdateNoticeSection()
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

/// The owner's one-time "A new wait. is ready" push, for testers on older builds,
/// including builds 12 and older that have no pop-up. Once per build.
private struct UpdateNoticeSection: View {
    @State private var status: AppUpdates.NoticeStatus?
    @State private var result: String?
    @State private var sending = false
    @State private var asks = false
    private var build: Int { AppUpdates.shared.current }

    var body: some View {
        Section {
            Button {
                asks = true
            } label: {
                Label(sending ? "Sending…" : "Tell testers to update", systemImage: "arrow.down.app")
            }
            .disabled(sending || alreadySent)
        } header: {
            Text("New build")
        } footer: {
            Text(footer)
        }
        .task { status = await AppUpdates.shared.noticeStatus() }
        .confirmationDialog("Send one notification to testers on builds older than \(build)?",
                            isPresented: $asks, titleVisibility: .visible) {
            Button("Send") { Task { await send() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("“A new wait. is ready. Open TestFlight and tap Update.” Only once for this build.")
        }
    }

    private var alreadySent: Bool { (status?.sentFor ?? 0) >= build }

    private var footer: String {
        if let result { return result }
        let intro = "Sends one notification to phones on an older build. Use it once TestFlight says build \(build) is ready for testers."
        guard let status else { return intro }
        if !status.canPush { return "Apple's push key isn't set up on the server yet (backend/README.md, push notifications)." }
        if alreadySent { return "Sent for build \(status.sentFor ?? build)." }
        let phones = status.waiting == 1 ? "1 phone is" : "\(status.waiting) phones are"
        return status.latest == nil ? intro : "\(intro) Right now \(phones) on a build older than \(status.latest ?? build)."
    }

    private func send() async {
        sending = true
        defer { sending = false }
        switch await AppUpdates.shared.sendNotice() {
        case .sent(let count): result = count == 1 ? "Sent to 1 phone." : "Sent to \(count) phones."
        case .alreadySent: result = "Already sent for this build."
        case .noPush: result = "Apple's push key isn't set up on the server yet."
        case .noBuild: result = "No TestFlight build is out yet. Send this from the app installed by TestFlight."
        case .failed: result = "Couldn't send. Check the connection and try again."
        }
        status = await AppUpdates.shared.noticeStatus()
    }
}
