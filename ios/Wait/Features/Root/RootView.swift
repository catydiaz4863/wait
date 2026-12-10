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
    @State private var account = Account.shared
    @AppStorage(SetupAnswers.doneKey) private var setupDone = false
    @AppStorage(FirstLookView.seenKey) private var firstLookSeen = false
    /// The swipe-through, the first time.
    @State private var showsOnboarding = !UserDefaults.standard.bool(forKey: OnboardingView.seenKey)

    /// First the swipe-through, then signing in, then the four questions, then the app.
    var body: some View {
        Group {
            if account.needsSignIn {
                SignInView()
            } else if !setupDone {
                SetupView()
            } else {
                tabs
                    .overlay {
                        if !firstLookSeen && !showsOnboarding {
                            FirstLookView()
                                .onAppear { tab = .home }
                        }
                    }
            }
        }
        .fullScreenCover(isPresented: $showsOnboarding) {
            OnboardingView()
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
        .overlay(alignment: .top) {
            if store.isTesting {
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
        .sheet(isPresented: $router.showsDebrief) {
            DebriefView()
                .environment(store)
                .environment(SyncService.shared)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $router.capture) { request in
            CaptureView(start: request.start, screen: request.screen)
                .environment(store)
                .environment(SyncService.shared)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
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
                .presentationDetents([.medium, .large])
        }
        .task {
            // Opened while a wake-up chat is on: go straight to it.
            if WakeUpCenter.shared.active != nil { router.showsWakeChat = true }
            // The swipe-through asks for notifications itself, when it makes sense.
            if !showsOnboarding, await NotificationManager.shared.authorizationStatus() == .notDetermined {
                _ = await NotificationManager.shared.requestPermission()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                now = Date()
                store.runMaintenance()
                if WakeUpCenter.shared.active != nil { router.showsWakeChat = true }
                // Keeps the 7-day window of briefs and sweeps rolling forward.
                NotificationScheduler.shared.reschedule(items: store.items)
                Task { await SyncService.shared.sync() }
            case .background:
                SyncService.shared.syncBeforeSuspending()
            default:
                break
            }
        }
    }
}

extension RootView {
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
