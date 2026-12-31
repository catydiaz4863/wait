import SwiftUI

/// The four tabs, plus the "app woke up" housekeeping they all share.
struct RootView: View {
    enum Tab: Hashable {
        case home, calendar, lists, habits
        /// The space in the middle of the tab bar where the wait. button sits.
        case wait
    }

    @Environment(ItemStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: Tab = .home
    @State private var lastTab: Tab = .home
    @State private var now = Date()
    @State private var router = AppRouter.shared
    /// The chat sheet's height: full to type, half to talk (hold the button). Then it stays
    /// where I put it, and goes full each time I send (see CaptureView.detent).
    @State private var chatDetent: PresentationDetent = .large
    @AppStorage(TestMode.hidesTagKey) private var hidesTestTag = false
    @State private var account = Account.shared
    @AppStorage(SetupAnswers.doneKey) private var setupDone = false
    @AppStorage(NameStep.doneKey) private var nameStepDone = false
    /// The welcome screen, the first time (and set up before it existed: never).
    @AppStorage(WelcomeView.seenKey) private var welcomeSeen = false
    /// 🎁 What's new (50): the first time the app opens after an update.
    @State private var whatsNew: WhatsNew.Release?
    /// "A new wait. is ready" (TestFlight builds only).
    @State private var updates = AppUpdates.shared
    @State private var updateDetent: PresentationDetent = .medium
    /// The "hold to talk" hint is up.
    @State private var holdHint: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// First the welcome (with signing in), then your name, then two setup screens, then the app.
    /// Talking (holding the button) opens it halfway, so I still see the screen; the rest full.
    static func firstDetent(_ start: CaptureView.Start) -> PresentationDetent {
        switch start {
        case .voice, .recorded: return .medium
        case .typing, .photos, .camera, .whatNow, .prefilled, .pasted, .reply: return .large
        }
    }

    var body: some View {
        Group {
            if account.needsSignIn {
                WelcomeView(signsIn: true)
            } else if !welcomeSeen && !setupDone {
                WelcomeView(signsIn: false)
            } else if NameStep.needed(signedIn: account.accountId != nil, setupDone: setupDone,
                                      loaded: Friends.shared.loadedOnce, name: Friends.shared.myName,
                                      stepDone: nameStepDone) {
                // 57.1: a name first, so nobody shows up as "A friend".
                NameStep()
            } else if !setupDone {
                SetupView()
            } else {
                tabs
            }
        }
        // A brand-new start counts today's notes as seen; someone set up before gets them.
        .onAppear { WhatsNew.startTracking(isSetUp: setupDone) }
        // Know my name early, so a missing one is asked for before anything else (57.1).
        .task(id: account.accountId) {
            if account.accountId != nil, !Friends.shared.loadedOnce { await Friends.shared.load() }
        }
    }

    /// Closes What's new for good, and opens the spot if it was Show me.
    private func closeWhatsNew(_ target: WhatsNew.Target?) {
        WhatsNew.markSeen()
        whatsNew = nil
        switch target {
        case .todos:
            tab = .lists
            router.highlightTodos = UUID()
        case .calendar:
            tab = .calendar
        case nil:
            break
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            HomeView(now: now)
                .bottomFade()
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Tab.home)
            CalendarView(now: now)
                .bottomFade()
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(Tab.calendar)
            // Room for the wait. button, drawn over it (below).
            Color.clear
                .tabItem { Text(" ") }
                .tag(Tab.wait)
            ListsView()
                .bottomFade()
                .tabItem { Label("Lists", systemImage: "list.bullet.rectangle") }
                .tag(Tab.lists)
            HabitsView(now: now)
                .bottomFade()
                .tabItem { Label("Habits", systemImage: "leaf") }
                .tag(Tab.habits)
        }
        .tint(Theme.activeNavigation)
        .onAppear {
            // Only set-up people reach the tabs (a fresh start was counted in body's onAppear).
            WhatsNew.startTracking(isSetUp: true)
            whatsNew = WhatsNew.toShow(seen: WhatsNew.seen())
        }
        .fullScreenCover(item: $whatsNew) { release in
            WhatsNewView(release: release) { target in closeWhatsNew(target) }
        }
        // A newer TestFlight build: asked when the app opens, shown once it's quiet.
        .task(id: "\(scenePhase == .active)-\(whatsNew == nil)") {
            guard scenePhase == .active else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            await updates.check(canShow: canShowUpdate)
        }
        .sheet(isPresented: $updates.showsCard, onDismiss: {
            updates.closed()
            updateDetent = .medium
        }) {
            UpdateCard(build: updates.newer ?? updates.current, detent: $updateDetent)
                .presentationDetents([.medium, .large], selection: $updateDetent)
                .presentationDragIndicator(.visible)
        }
        // A tip's "Try it" for See with… (42.5): the Calendar opens the picker.
        .onChange(of: router.seeWithTap) { _, tap in
            if tap != nil { tab = .calendar }
        }
        .onChange(of: router.seeWithFriend) { _, id in
            if id != nil { tab = .calendar }
        }
        // A tip's button for Habits or the Month: that tab opens the rest.
        .onChange(of: router.goTo) { _, goTo in
            switch goTo?.place {
            case .habits?, .newChallenge?: tab = .habits
            case .month?: tab = .calendar
            case nil: break
            }
        }
        .onChange(of: tab) { old, new in
            // The space under the button got the tap: stay put and open the chat.
            if new == .wait {
                tab = old
                router.capture = CaptureRequest(start: .typing, screen: chatScreen)
            } else {
                lastTab = new
            }
        }
        .overlay(alignment: .bottom) {
            WaitButton(screen: chatScreen)
                .padding(.bottom, Self.buttonLift)
        }
        .overlay(alignment: .bottom) {
            if let holdHint {
                HoldHintBubble(text: holdHint)
                    .padding(.bottom, Self.buttonLift + 76)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .overlay(alignment: .bottom) {
            UndoPill().padding(.bottom, Self.buttonLift + 76)
        }
        // The + floats bottom right on Home and the Calendar, above the tabs (39.4).
        // Drawn here so the soft fade under the tabs never covers it.
        .overlay(alignment: .bottomTrailing) {
            if tab == .home || tab == .calendar {
                AddButton(floating: true) {
                    router.addTap = AppRouter.AddTap(screen: tab == .calendar ? .calendar : .home)
                }
                .padding(.trailing, 20)
                .padding(.bottom, Self.buttonLift + 80)
                .transition(.opacity)
            }
        }
        .task(id: idleKey) { await waitThenHint() }
        .overlay(alignment: .top) {
            if store.isTesting && !hidesTestTag {
                Text("TEST MODE")
                    .font(.caption2.weight(.bold))
                    .tracking(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Theme.warning, in: Capsule())
                    .foregroundStyle(.black)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Test mode is on")
            }
        }
        .sheet(item: $router.openPlan) { plan in
            PlanView(planId: plan.id)
        }
        .sheet(item: $router.openChallenge) { challenge in
            ChallengeView(id: challenge.id)
                .environment(store)
        }
        .modifier(NotificationSheets(router: router, store: store))
        .fullScreenCover(item: $router.wrap) { request in
            WrapView(monthly: request.monthly)
        }
        .sheet(isPresented: $router.showsDebrief) {
            DebriefView()
                .environment(store)
                .environment(SyncService.shared)
                .presentationDragIndicator(.visible)
        }
        .onChange(of: router.capture?.id) { _, id in
            guard id != nil, let start = router.capture?.start else { return }
            chatDetent = Self.firstDetent(start)
        }
        .sheet(item: $router.capture) { request in
            CaptureView(start: request.start, screen: request.screen, detent: $chatDetent)
                .environment(store)
                .environment(SyncService.shared)
                .presentationDetents([.medium, .large], selection: $chatDetent)
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        // "📸 Snap it" on the next-schedule ask (38.5).
        .sheet(item: Binding(
            get: { router.schedulePhoto.map(PhotoTarget.init) },
            set: { router.schedulePhoto = $0?.id })
        ) { target in
            SchedulePhotoSheet(scheduleId: target.id)
                .environment(store)
        }
        // 📸 A diary's reminder or calendar block tapped (65.8): the camera, or today's page.
        .fullScreenCover(item: Binding(
            get: { router.diaryCapture.map(PhotoTarget.init) },
            set: { router.diaryCapture = $0?.id })
        ) { target in
            DiaryCaptureView(listId: target.id)
                .environment(store)
        }
        // "👀 Angel wants to see your work schedule" tapped (40.7 → 40.9).
        .sheet(item: Binding(
            get: { router.freeAsk.map(PhotoTarget.init) },
            set: { router.freeAsk = $0?.id })
        ) { target in
            FreeAskSheet(friendId: target.id)
        }
        // Just became friends: what can they see (40.6)?
        .sheet(item: Binding(
            get: { router.freeQuestion.map(PhotoTarget.init) },
            set: { router.freeQuestion = $0?.id })
        ) { target in
            FreeLevelQuestion(friendId: target.id)
        }
        .fullScreenCover(isPresented: $router.showsWakeChat) {
            WakeUpChatView()
        }
        .sheet(item: Binding(
            get: { router.wakeSetupItemId.map(WakeSetupTarget.init) },
            set: { router.wakeSetupItemId = $0?.id })
        ) { target in
            WakeUpSheet(itemId: target.id)
                .environment(store)
                .presentationDetents([.large])
        }
        .task {
            // Renewals and purchases made elsewhere; what this account gets.
            Membership.shared.start()
            // My settings go up when they change, and come down from my other phones (S2).
            SettingsBackup.shared.start()
            // Opened while a wake-up chat is on: go straight to it.
            if WakeUpCenter.shared.active != nil { router.showsWakeChat = true }
            // Setup asks for notifications itself; someone who switched them off there isn't asked again.
            if !UserDefaults.standard.bool(forKey: SetupAnswers.notificationsOffKey),
               await NotificationManager.shared.authorizationStatus() == .notDetermined {
                _ = await NotificationManager.shared.requestPermission()
            }
        }
        // Friends' changes, invites and requests, while the app is open.
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await LiveRefresh.whileOpen() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                now = Date()
                store.runMaintenance()
                if WakeUpCenter.shared.active != nil { router.showsWakeChat = true }
                // Keeps the 7-day window of briefs and sweeps rolling forward.
                NotificationScheduler.shared.reschedule(items: store.items)
                Task {
                    await LiveRefresh.now()
                    // Answers from notifications that didn't go through (N3).
                    await NotificationSends.retryPending()
                    AppBadge.update()
                    // Quiet hours or time zone changed: friends' pushes follow (N12).
                    await Friends.shared.refreshPushSettings()
                    // Friends' answers and invites done offline (X2).
                    await FriendOutbox.flush()
                    // Settings I changed on my other phone (S2).
                    await SettingsBackup.shared.pull()
                }
            case .background:
                SyncService.shared.syncBeforeSuspending()
                AppBadge.update()
            default:
                break
            }
        }
    }
}

extension RootView {
    /// Anything here starts the 30 seconds over: changing tabs, a sheet, leaving the app.
    private var idleKey: String {
        "\(tab)-\(router.capture != nil)-\(router.showsDebrief)-\(router.showsWakeChat)-"
            + "\(router.wakeSetupItemId ?? "")-\(scenePhase == .active)"
    }

    private func waitThenHint() async {
        holdHint = nil
        guard tab == .home, scenePhase == .active,
              router.capture == nil, !router.showsDebrief, !router.showsWakeChat,
              router.wakeSetupItemId == nil,
              HoldHint.canShow(now: Date()) else { return }
        do { try await Task.sleep(for: HoldHint.idle) } catch { return }
        HoldHint.noteShown(now: Date())
        withAnimation(.easeOut(duration: 0.6)) { holdHint = HoldHint.text(now: Date()) }
        do { try await Task.sleep(for: HoldHint.visible) } catch { return }
        withAnimation(.easeIn(duration: 0.8)) { holdHint = nil }
    }

    /// Nothing else is up, so the update card doesn't land on top of something.
    private var canShowUpdate: Bool {
        let sheetsClosed = whatsNew == nil && router.capture == nil && !router.showsDebrief
            && !router.showsWakeChat && router.openPlan == nil && router.openChallenge == nil && router.wrap == nil
        let notificationClosed = router.openItemId == nil && router.openLink == nil
        return sheetsClosed && notificationClosed && router.openFriend == nil && !router.showsInbox
    }

    /// Where the wait. button sits above the bottom edge: the middle of the tab bar.
    static var buttonLift: CGFloat {
        if #available(iOS 26, *) { return 4 }
        return -2
    }

    /// Where the chat is opened from: the tab, or the list that's open on Lists.
    var chatScreen: ChatScreen {
        switch tab {
        case .home, .wait: return .home
        case .calendar: return .calendar
        case .habits: return .habits
        case .lists:
            if let list = router.openList { return .list(id: list.id, name: list.name) }
            return .lists
        }
    }
}

/// The plan a wake-up sheet is about.
private struct WakeSetupTarget: Identifiable {
    let id: String
}

extension View {
    /// A soft fade under the floating tab bar, so what scrolls behind it doesn't
    /// compete with the tabs and the wait. button.
    func bottomFade() -> some View {
        overlay(alignment: .bottom) {
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.92), Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 96)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// What a tapped notification opens (N1, N2), kept apart so RootView's body stays small
/// enough for the compiler.
private struct NotificationSheets: ViewModifier {
    @Bindable var router: AppRouter
    let store: ItemStore

    private var openItem: ItemEditorView.Target? {
        guard let id = router.openItemId, let item = store.items.first(where: { $0.id == id }) else { return nil }
        return .edit(item)
    }

    func body(content: Content) -> some View {
        content
            // A notification tapped (N1, N2): what it's about.
            .sheet(item: Binding(
                get: { openItem },
                set: { if $0 == nil { router.openItemId = nil } })
            ) { target in
                ItemEditorView(target: target)
                    .environment(store)
            }
            .sheet(item: $router.openLink) { link in
                ChatLinkSheet(link: link) { router.openLink = nil }
                    .environment(store)
            }
            .sheet(item: Binding(
                get: { router.openFriend.map(PhotoTarget.init) },
                set: { router.openFriend = $0?.id })
            ) { target in
                NavigationStack {
                    FriendView(friendId: target.id)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { router.openFriend = nil }
                            }
                        }
                }
                .tint(Theme.primary)
                .environment(store)
            }
            .sheet(isPresented: $router.showsInbox) {
                InboxSheet(now: Date())
                    .environment(store)
            }
    }
}
