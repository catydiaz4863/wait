import SwiftUI

/// Settings, behind the gear on Home: about you, places, look & sound, nudges, help, and
/// the account at the bottom. (Me and my people are behind the person icon: YouView.)
struct SettingsView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @AppStorage(ItemStore.asksBeforeMovingKey) private var asksBeforeMovingAgain = true
    @AppStorage(TranscribeService.Engine.storageKey) private var voiceEngine = TranscribeService.Engine.whisper.rawValue
    @State private var theme = ThemeSettings.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @AppStorage(AreaFilter.storageKey) private var areaFilter = ""
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue
    @State private var showsTutorial = false
    @State private var account = Account.shared
    @State private var confirmsSignOut = false
    @State private var confirmsDelete = false
    @State private var confirmsDeleteAgain = false
    @State private var isLeaving = false
    @State private var accountProblem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("About you") {
                    NavigationLink {
                        MemoryView()
                    } label: {
                        Label("What wait. knows", systemImage: "brain")
                    }
                    NavigationLink {
                        HowYouPlanView()
                    } label: {
                        LabeledContent {
                            Text(SetupAnswers.current().planning.shortLabel)
                        } label: {
                            Label("How you plan & your day", systemImage: "slider.horizontal.3")
                        }
                    }
                    NavigationLink {
                        SchedulesView()
                    } label: {
                        LabeledContent {
                            Text(store.schedules.isEmpty ? "None" : "\(store.schedules.count)")
                        } label: {
                            Label("Work & school hours", systemImage: "briefcase")
                        }
                    }
                    NavigationLink {
                        CalendarSettingsView()
                    } label: {
                        LabeledContent {
                            Text(CalendarService.shared.hasAccess && CalendarService.shared.prefs.on ? "On" : "Off")
                        } label: {
                            Label("Calendars", systemImage: "calendar")
                        }
                    }
                    Toggle(isOn: $areasOn) {
                        Label("Keep school & work apart", systemImage: "square.split.2x1")
                    }
                    .onChange(of: areasOn) { _, on in
                        if !on { areaFilter = "" }
                    }
                }

                Section("Places & wake-ups") {
                    NavigationLink {
                        LocationSettingsView()
                    } label: {
                        LabeledContent {
                            Text(LocationLevel(rawValue: locationLevel)?.title ?? "")
                        } label: {
                            Label("My places & location", systemImage: "location")
                        }
                    }
                    NavigationLink {
                        WakeUpDefaultsView()
                    } label: {
                        Label("Wake-ups", systemImage: "alarm")
                    }
                }

                Section("Look & sound") {
                    NavigationLink {
                        AppearanceView()
                    } label: {
                        LabeledContent {
                            Text(theme.choice.label)
                        } label: {
                            Label("Appearance", systemImage: "paintpalette")
                        }
                    }
                    Picker(selection: $voiceEngine) {
                        ForEach(TranscribeService.Engine.allCases) { engine in
                            Text(engine.label).tag(engine.rawValue)
                        }
                    } label: {
                        Label("Voice", systemImage: "waveform")
                    }
                }

                Section {
                    NavigationLink {
                        NotificationStyleView()
                    } label: {
                        LabeledContent {
                            Text(NotificationSettings.current().style.title)
                        } label: {
                            Label("Notification style", systemImage: "bell.badge")
                        }
                    }
                    NavigationLink {
                        NotificationTestView()
                    } label: {
                        Label("Test notifications", systemImage: "bell.and.waves.left.and.right")
                    }
                    Toggle(isOn: $asksBeforeMovingAgain) {
                        Label("Ask before I move something again", systemImage: "arrow.uturn.right")
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("From the third time you move something yourself, wait. asks: move it, drop it, or leave it.")
                }

                Section("Help") {
                    Button {
                        showsTutorial = true
                    } label: {
                        Label("How wait. works", systemImage: "sparkles")
                    }
                    NavigationLink {
                        FeatureChecklistView { dismiss() }
                    } label: {
                        Label("Things wait. can do", systemImage: "checklist")
                    }
                }

                if account.showsTestTools {
                    Section("More") {
                        NavigationLink {
                            TestModeSettingsView()
                        } label: {
                            LabeledContent {
                                Text(store.isTesting ? "On" : "Off")
                            } label: {
                                Label("Test mode", systemImage: "testtube.2")
                            }
                        }
                        NavigationLink {
                            DeveloperSettingsView()
                        } label: {
                            Label("Developer", systemImage: "hammer")
                        }
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle")
                            .font(.title3)
                            .foregroundStyle(Theme.primary)
                            .frame(width: 40, height: 40)
                            .background(Theme.primarySoft, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.isRequired ? "Signed in with Apple" : "On this phone")
                                .font(.body.weight(.semibold))
                            SyncStatusText()
                                .font(.footnote)
                        }
                    }
                    .padding(.vertical, 2)
                    NavigationLink {
                        BackupSettingsView()
                    } label: {
                        LabeledContent {
                            SyncStatusText(short: true)
                        } label: {
                            Label("Backup & your data", systemImage: "icloud")
                        }
                    }
                } header: {
                    Text("Account")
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
                    } footer: {
                        Text("Signing out clears this phone; your stuff stays in your account for next time.")
                    }
                    .disabled(isLeaving)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .fullScreenCover(isPresented: $showsTutorial) { OnboardingView() }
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

/// Settings → Appearance: light or dark, the themes, contrast and the app icon, on their own
/// page so they don't take over the main screen.
struct AppearanceView: View {
    var body: some View {
        Form {
            ThemeSection()
            AppIconSection()
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}
