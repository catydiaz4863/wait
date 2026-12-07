import SwiftUI

/// Settings → Test mode: switch to a separate copy of wait. for trying things out.
struct TestModeSettingsView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync

    @State private var filledSample = false
    @State private var confirmsErase = false

    var body: some View {
        Form {
            Section {
                Toggle("Test mode", isOn: Binding(
                    get: { store.isTesting },
                    set: { on in
                        store.useTestMode(on)
                        filledSample = false
                        Haptics.tap()
                    }))
                    .disabled(sync.status == .syncing)
            } footer: {
                Text(store.isTesting
                     ? "You're in test mode: a separate copy of wait. Nothing here is backed up or sends reminders. Your real plans are safe and come back when you turn this off."
                     : "A separate copy of wait. for trying things out. Your real plans stay as they are and keep their reminders and backup.")
            }

            if store.isTesting {
                Section {
                    Button {
                        TestData.fill(store)
                        filledSample = true
                        Haptics.success()
                    } label: {
                        Label(filledSample ? "Added. Tap again for more" : "Add sample stuff", systemImage: "wand.and.stars")
                    }
                } footer: {
                    Text("A realistic week: plans, to-dos (some overdue), a trip, lists, habits with history, and a to-do you've already moved twice.")
                }

                Section {
                    Button(role: .destructive) {
                        confirmsErase = true
                    } label: {
                        Label("Erase test data", systemImage: "trash")
                    }
                } footer: {
                    Text("Only test mode's copy. Your real data isn't touched.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Test mode")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Erase all test data?", isPresented: $confirmsErase, titleVisibility: .visible) {
            Button("Erase test data", role: .destructive) {
                store.eraseEverything()
                filledSample = false
                Haptics.success()
            }
        } message: {
            Text("Everything in test mode goes. Your real data isn't touched.")
        }
    }
}
