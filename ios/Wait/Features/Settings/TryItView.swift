import SwiftUI

/// Settings → Help → Try a sample week: test mode with a realistic week already in it,
/// so anyone (App Review too) can see wait. full without typing everything in. The
/// real stuff stays untouched, keeps its reminders and backup, and comes back with one tap.
struct TryItView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TestMode.hidesTagKey) private var hidesTag = false
    @State private var showsWrap = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.isTesting ? "🧪 You're in the sample week" : "🧪 See wait. with a full week")
                        .font(.title3.weight(.bold))
                    Text(store.isTesting
                         ? "Everything here is pretend: tap around, check things off, talk to the chat. Nothing is backed up or sends reminders."
                         : "Plans, to-dos (some late), a trip, lists and habits with history. It goes in a separate copy, so your real stuff isn't touched.")
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            }

            Section {
                if store.isTesting {
                    Button {
                        store.useTestMode(false)
                        Haptics.success()
                        dismiss()
                    } label: {
                        Label("Back to my real stuff", systemImage: "arrow.uturn.backward")
                    }
                    Button {
                        store.eraseEverything()
                        TestData.fill(store)
                        Haptics.success()
                    } label: {
                        Label("Start the sample week over", systemImage: "arrow.counterclockwise")
                    }
                } else {
                    Button {
                        store.useTestMode(true)
                        if store.items.isEmpty { TestData.fill(store) }
                        Haptics.success()
                        dismiss()
                    } label: {
                        Label("Show me a sample week", systemImage: "wand.and.stars")
                    }
                    .disabled(sync.status == .syncing)
                }
            } footer: {
                Text(store.isTesting
                     ? "Maya, Diego, Leo, Priya and Jordan are pretend friends. Nothing you do with them leaves your phone, and your real friends don't see any of it."
                     : "Come back here any time to go back. A TEST MODE tag shows at the top while it's on.")
            }

            if store.isTesting {
                Section {
                    Toggle(isOn: $hidesTag) {
                        Label("Hide the TEST MODE tag", systemImage: "eye.slash")
                    }
                    Button {
                        showsWrap = true
                    } label: {
                        Label("Show this week's wrap", systemImage: "gift")
                    }
                } header: {
                    Text("For screenshots and videos")
                } footer: {
                    Text("Widgets and the big lock-screen cards show the sample week too while it's on. Your real ones come back when you go back.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .fullScreenCover(isPresented: $showsWrap) { WrapView(monthly: false) }
        .navigationTitle("Sample week")
        .navigationBarTitleDisplayMode(.inline)
    }
}
