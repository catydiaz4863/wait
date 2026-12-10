import SwiftUI

/// The four tabs, plus the "app woke up" housekeeping they all share.
struct RootView: View {
    enum Tab: Hashable {
        case home, calendar, lists, habits
    }

    @Environment(ItemStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: Tab = .home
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
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Tab.home)
            CalendarView(now: now)
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(Tab.calendar)
            ListsView()
                .tabItem { Label("Lists", systemImage: "list.bullet.rectangle") }
                .tag(Tab.lists)
            HabitsView(now: now)
                .tabItem { Label("Habits", systemImage: "leaf") }
                .tag(Tab.habits)
        }
        .tint(Theme.activeNavigation)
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

/// The plan a wake-up sheet is about.
private struct WakeSetupTarget: Identifiable {
    let id: String
}
