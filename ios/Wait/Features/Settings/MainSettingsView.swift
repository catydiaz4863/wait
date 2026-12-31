import SwiftUI

/// Settings, behind the gear on Home: me on top (account, backup, sign out), then five
/// short groups, each one tap from what's inside. Switches live inside the page they
/// belong to. (Me and my people are behind the person icon: YouView.)
struct SettingsView: View {
    @Environment(ItemStore.self) private var store
    @State private var theme = ThemeSettings.shared
    @State private var friends = Friends.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AIConsent.key) private var aiConsent = false
    @AppStorage(CrashReporter.enabledKey) private var sendsCrashReports = true
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue
    @State private var account = Account.shared
    @State private var updates = AppUpdates.shared
    @State private var membership = Membership.shared
    @State private var showsPlus = false

    var body: some View {
        NavigationStack {
            Form {
                // A newer TestFlight build: stays here until they update (no more pop-ups).
                if let newer = updates.newer {
                    Section {
                        Button {
                            updates.openTestFlight()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.down.to.line")
                                    .foregroundStyle(Theme.primary)
                                    .frame(width: 34, height: 34)
                                    .background(Theme.surface, in: Circle())
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(brand: "A new wait. is ready")
                                        .font(.body.weight(.semibold))
                                    Text("Build \(newer) · tap to update")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.secondaryText)
                                    .accessibilityHidden(true)
                            }
                        }
                        .foregroundStyle(Theme.text)
                        .listRowBackground(Theme.primarySoft)
                    }
                }

                Section {
                    NavigationLink {
                        AccountView { dismiss() }
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(name: friends.myName ?? "Me", id: "me", size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(friends.myName ?? (account.isRequired ? "Signed in with Apple" : "On this phone"))
                                    .font(.body.weight(.semibold))
                                Text("Account, backup & your data")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    Button {
                        showsPlus = true
                    } label: {
                        LabeledContent {
                            Text(membershipValue)
                        } label: {
                            Label {
                                Text(brand: "wait. Plus")
                            } icon: {
                                Image(systemName: "sparkles")
                            }
                        }
                    }
                    .foregroundStyle(Theme.text)
                }

                Section("Your day") {
                    row("How you plan", "slider.horizontal.3", SetupAnswers.current().planning.shortLabel) {
                        HowYouPlanView()
                    }
                    row("Work & school", "briefcase", store.schedules.isEmpty ? "None" : "\(store.schedules.count)") {
                        SchedulesView()
                    }
                    row("Calendars", "calendar", calendarsValue) {
                        CalendarSettingsView()
                    }
                }

                NotificationsOffLine()

                Section("Alerts") {
                    row("Notifications", "bell.badge", NotificationSettings.current().style.title) {
                        NotificationsView()
                    }
                    row("Your wrap", "gift", WrapSettings.frequency == .off ? "Off" : nil) {
                        WrapSettingsView()
                    }
                }

                Section("wait. & you") {
                    row("Chat & AI", "bubble.left.and.text.bubble.right", aiConsent ? "On" : "Off") { AIConsentSettingsView() }
                    row("What wait. knows", "brain", nil) { MemoryView() }
                    row("My places", "location", LocationLevel(rawValue: locationLevel)?.title) {
                        LocationSettingsView()
                    }
                    if Friends.shared.isAvailable {
                        row("Sharing my time", "person.2", Friends.shared.freeOff ? "Off" : "On") {
                            FreeTimeSettingsView()
                        }
                    }
                }

                Section("Look & feel") {
                    row("Appearance & voice", "paintpalette", theme.choice.label) { AppearanceView() }
                }

                Section {
                    row("Things wait. can do", "checklist", nil) { FeatureChecklistView { dismiss() } }
                    row("What's new", "gift", WhatsNew.all.first?.date) { WhatsNewHistoryView() }
                    row("Try a sample week", "wand.and.stars", store.isTesting ? "On" : nil) { TryItView() }
                    Toggle(isOn: $sendsCrashReports) {
                        Label("Send crash reports", systemImage: "ladybug")
                    }
                    if let server = SyncService.shared.config?.baseURL {
                        Link(destination: server.appendingPathComponent("support")) {
                            Label("Get help", systemImage: "questionmark.circle")
                        }
                        Link(destination: server.appendingPathComponent("privacy")) {
                            Label("Privacy policy", systemImage: "hand.raised")
                        }
                    }
                } header: {
                    Text("Help")
                } footer: {
                    // The same number TestFlight shows, so testers can say which build they're on.
                    Text(Self.versionLine)
                }

                if account.showsTestTools {
                    Section("For testing") {
                        if account.isOwner {
                            row("Crashes", "ladybug", nil) { CrashesView() }
                        }
                        row("Test mode", "testtube.2", store.isTesting ? "On" : "Off") { TestModeSettingsView() }
                        row("Developer", "hammer", nil) { DeveloperSettingsView() }
                        if account.isOwner {
                            row("Reports", "exclamationmark.bubble", nil) { ReportsView() }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .sheet(isPresented: $showsPlus) { PlusView() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    /// "wait. 0.1.0 (build 721)": matches "0.1.0 (721)" in TestFlight.
    private static var versionLine: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        return "wait. \(version) (build \(UpdateNotice.build(from: info)))"
    }

    /// "2 shown", "Off"
    private var calendarsValue: String {
        let phone = CalendarService.shared
        guard phone.hasAccess, phone.prefs.on else { return "Off" }
        let count = phone.calendars.filter { CalendarMirror.isShown($0, prefs: phone.prefs) }.count
        return "\(count) shown"
    }

    /// Every row the same: icon, name, what it's set to now.
    /// Free, Plus, Plus + Photos, or Free for you (the owner and the people they added).
    private var membershipValue: String {
        if membership.isComp { return "Free for you" }
        if membership.status?.why == .beta { return "Beta" }
        switch membership.tier {
        case .free: return "Free"
        case .plus: return "Plus"
        case .photos: return "Plus + Photos"
        }
    }

    private func row<Destination: View>(_ title: String, _ symbol: String, _ value: String?,
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            LabeledContent {
                if let value { Text(value) }
            } label: {
                Label(title, systemImage: symbol)
            }
        }
    }
}

/// Settings → Notifications: the style, wake-ups and a test one, together.
struct NotificationsView: View {
    @State private var badgeOn = AppBadge.isOn

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $badgeOn) {
                    Label("Red number on the app icon", systemImage: "app.badge")
                }
                .onChange(of: badgeOn) { _, on in AppBadge.isOn = on }
            } footer: {
                Text("How many things are waiting on your answer. Off by default, so the icon never nags.")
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
                    WakeUpDefaultsView()
                } label: {
                    Label("Wake-ups", systemImage: "alarm")
                }
                NavigationLink {
                    NotificationTestView()
                } label: {
                    Label("Send a test one", systemImage: "bell.and.waves.left.and.right")
                }
            } footer: {
                Text("Calendar events: pick who lets you know in Settings → Calendars.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings → me: how I'm signed in, backup, and signing out or deleting, away from the
/// main page so it's never tapped by accident.
struct AccountView: View {
    @State private var account = Account.shared
    @State private var confirmsSignOut = false
    @State private var confirmsDelete = false
    @State private var confirmsDeleteAgain = false
    @State private var isLeaving = false
    @State private var accountProblem: String?
    /// Changes that haven't reached the account yet, and can't right now (S1).
    @State private var hasUnsaved = false
    /// Signed out or deleted: close Settings.
    let left: () -> Void

    var body: some View {
        Form {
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
            } footer: {
                Text("Your name and friend code are under the person icon on Home.")
            }

            if account.isRequired {
                Section {
                    Button("Sign out") {
                        isLeaving = true
                        Task {
                            hasUnsaved = await account.hasUnsavedChanges()
                            isLeaving = false
                            confirmsSignOut = true
                        }
                    }
                        .confirmationDialog(hasUnsaved ? "Some changes haven't saved yet" : "Sign out?",
                                            isPresented: $confirmsSignOut, titleVisibility: .visible) {
                            Button(hasUnsaved ? "Sign out anyway" : "Sign out", role: .destructive) {
                                leave { await account.signOut() }
                            }
                        } message: {
                            Text(hasUnsaved
                                 ? "Some of what you added or changed on this phone hasn't reached your account, because you're offline. Signing out now loses it. Get online first, then sign out."
                                 : "This phone gets cleared. Everything comes back when you sign in again.")
                        }
                    Button("Delete my account…", role: .destructive) { confirmsDelete = true }
                        .confirmationDialog("Delete your account?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Delete account", role: .destructive) { confirmsDeleteAgain = true }
                        } message: {
                            Text("Every plan, list, habit and memory, in your account and on this phone. If you pay for Plus, Apple keeps charging until you cancel it in Settings › Apple Account › Subscriptions.")
                        }
                    if let accountProblem {
                        Text(accountProblem)
                            .font(.footnote)
                            .foregroundStyle(Theme.error)
                        if let support = SupportLink.url {
                            Link("Contact support", destination: support)
                                .font(.footnote.weight(.semibold))
                        }
                    }
                } footer: {
                    Text("Signing out clears this phone; your stuff stays in your account for next time.")
                }
                .disabled(isLeaving)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Really delete everything?", isPresented: $confirmsDeleteAgain) {
            Button("Delete forever", role: .destructive) {
                leave {
                    let code = try await AppleReauth.code()
                    try await account.deleteAccount(authorizationCode: code)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(brand: "This can't be undone. Apple asks you to confirm, so wait. is disconnected from your Apple ID too.")
        }
    }

    /// Sign out or delete, then back to the sign-in screen.
    private func leave(_ work: @escaping () async throws -> Void) {
        isLeaving = true
        accountProblem = nil
        Task {
            do {
                try await work()
                left()
            } catch is CancellationError {
                // Closed Apple's sheet: nothing deleted, nothing to say.
            } catch {
                accountProblem = SupportLink.problem(error, nothingHappened: "nothing was deleted")
            }
            isLeaving = false
        }
    }
}

/// Settings → Appearance: light or dark, the themes, contrast and the app icon, on their own
/// page so they don't take over the main screen.
struct AppearanceView: View {
    @AppStorage(TranscribeService.Engine.storageKey) private var voiceEngine = TranscribeService.Engine.whisper.rawValue

    var body: some View {
        Form {
            ThemeSection()
            AppIconSection()
            Section {
                Picker(selection: $voiceEngine) {
                    ForEach(TranscribeService.Engine.allCases) { engine in
                        Text(engine.label).tag(engine.rawValue)
                    }
                } label: {
                    Label("Voice", systemImage: "waveform")
                }
            } header: {
                Text("Voice")
            } footer: {
                Text(brand: "How wait. turns what you say into text.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        // The preview stays put at the top while the themes scroll under it.
        .safeAreaInset(edge: .top, spacing: 0) {
            ThemePreview()
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
                .overlay(alignment: .bottom) { Divider() }
        }
        .navigationTitle("Appearance & voice")
        .navigationBarTitleDisplayMode(.inline)
    }
}
