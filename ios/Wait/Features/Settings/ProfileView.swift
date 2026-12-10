import SwiftUI

/// You: what wait. knows about you and your day, your places, and how you sort your
/// life. The personal stuff; Settings keeps the technical stuff.
struct ProfileView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @AppStorage(AreaFilter.storageKey) private var areaFilter = ""
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue
    @State private var showsTutorial = false
    @State private var showsSetup = false
    @State private var account = Account.shared
    @State private var confirmsSignOut = false
    @State private var confirmsDelete = false
    @State private var confirmsDeleteAgain = false
    @State private var isLeaving = false
    @State private var accountProblem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        MemoryView()
                    } label: {
                        Label("What wait. knows about you", systemImage: "brain")
                    }
                } footer: {
                    Text("What you like, your people, your routines, and the hours your day runs.")
                }

                Section {
                    NavigationLink {
                        LocationSettingsView()
                    } label: {
                        LabeledContent {
                            Text(LocationLevel(rawValue: locationLevel)?.title ?? "")
                        } label: {
                            Label("My places & location", systemImage: "location")
                        }
                    }
                }

                Section {
                    NavigationLink {
                        SchedulesView()
                    } label: {
                        LabeledContent {
                            Text(store.schedules.isEmpty ? "None" : "\(store.schedules.count)")
                        } label: {
                            Label("Work & school hours", systemImage: "briefcase")
                        }
                    }
                } footer: {
                    Text("Optional. So wait. plans around them and knows what \"after work\" means.")
                }

                Section {
                    Button {
                        showsSetup = true
                    } label: {
                        Label("How you plan & your day", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        showsTutorial = true
                    } label: {
                        Label("How wait. works", systemImage: "sparkles")
                    }
                } footer: {
                    Text("The four questions from the start: change them any time.")
                }

                Section {
                    NavigationLink {
                        WakeUpDefaultsView()
                    } label: {
                        Label("Wake-ups", systemImage: "alarm")
                    }
                } footer: {
                    Text("How long and how pushy the morning check-ins are, and a practice run.")
                }

                Section {
                    Toggle(isOn: $areasOn) {
                        Label("Separate school & work", systemImage: "square.split.2x1")
                    }
                    .onChange(of: areasOn) { _, on in
                        if !on { areaFilter = "" }
                    }
                } footer: {
                    Text(areasOn
                         ? "Things can be Personal, School or Work. Home gets chips to see just one, and the editor gets a picker."
                         : "For when school or work should stay apart from everything else. Off, there's nothing extra to think about.")
                }

                if account.isRequired {
                    Section {
                        Button("Sign out") { confirmsSignOut = true }
                        Button("Delete my account…", role: .destructive) { confirmsDelete = true }
                        if let accountProblem {
                            Text(accountProblem)
                                .font(.footnote)
                                .foregroundStyle(Theme.error)
                        }
                    } header: {
                        Text("Account")
                    } footer: {
                        Text("Signed in with Apple. Signing out clears this phone; your stuff stays in your account for next time.")
                    }
                    .disabled(isLeaving)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("You")
            .fullScreenCover(isPresented: $showsTutorial) { OnboardingView() }
            .fullScreenCover(isPresented: $showsSetup) { SetupView(changing: true).environment(store) }
            .confirmationDialog("Sign out?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    leave { await account.signOut() }
                }
            } message: {
                Text("This phone gets cleared. Everything comes back when you sign in again.")
            }
            .confirmationDialog("Delete your account?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) { confirmsDeleteAgain = true }
            } message: {
                Text("Every plan, list, habit and memory, in your account and on this phone.")
            }
            .alert("Really delete everything?", isPresented: $confirmsDeleteAgain) {
                Button("Delete forever", role: .destructive) {
                    leave { try await account.deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    /// Sign out or delete, then back to the sign-in screen.
    private func leave(_ work: @escaping () async throws -> Void) {
        isLeaving = true
        accountProblem = nil
        Task {
            do {
                try await work()
                dismiss()
            } catch {
                accountProblem = "Couldn't reach the backend, so nothing was deleted. Try again when you're online."
            }
            isLeaving = false
        }
    }
}
