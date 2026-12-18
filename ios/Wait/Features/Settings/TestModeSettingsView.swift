import SwiftUI

/// Settings → Test mode: switch to a separate copy of wait. for trying things out.
struct TestModeSettingsView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync

    @State private var filledSample = false
    @State private var confirmsErase = false
    @State private var practiceSet: Bool?
    @AppStorage(Ideas.alwaysKey) private var ideasAlways = false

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

            Section {
                Button {
                    Task {
                        practiceSet = await WakeUpCenter.shared.practice()
                        if practiceSet == true { Haptics.success() } else { Haptics.light() }
                    }
                } label: {
                    Label(practiceSet == true ? "Set for 1 minute from now" : "Practice a wake-up", systemImage: "alarm")
                }
            } footer: {
                Text(practiceSet == false
                     ? "wait. isn't allowed to set alarms (needs iOS 26). Check Settings → wait. → Alarms."
                     : "A real wake-up alarm in a minute, then a short check-in chat, so you can hear the sound and try it. Lock your phone to see it like in the morning.")
            }

            Section {
                Toggle(isOn: $ideasAlways) {
                    Label("Show ✨ What should I do? any day", systemImage: "sparkles")
                }
            } footer: {
                Text("Ideas on Home usually only show with 3+ free hours left today. This shows them now, for the next 3 hours, so you can try them at night. Turn it off when you're done.")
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
                        .confirmationDialog("Erase all test data?", isPresented: $confirmsErase, titleVisibility: .visible) {
                            Button("Erase test data", role: .destructive) {
                                store.eraseEverything()
                                filledSample = false
                                Haptics.success()
                            }
                        } message: {
                            Text("Everything in test mode goes. Your real data isn't touched.")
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
    }
}
