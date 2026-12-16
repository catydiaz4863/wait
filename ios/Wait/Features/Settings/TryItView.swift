import SwiftUI

/// Settings → Help → Try a sample week: test mode with a realistic week already in it,
/// so anyone (App Review too) can see wait. full without typing everything in. The
/// real stuff stays untouched, keeps its reminders and backup, and comes back with one tap.
struct TryItView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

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
                        TestData.fill(store)
                        Haptics.success()
                    } label: {
                        Label("Add more sample stuff", systemImage: "wand.and.stars")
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
                     ? "Friends are off in the sample week, since your friends are real."
                     : "Come back here any time to go back. A TEST MODE tag shows at the top while it's on.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Sample week")
        .navigationBarTitleDisplayMode(.inline)
    }
}
