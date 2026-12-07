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

    var body: some View {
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
        .task {
            if await NotificationManager.shared.authorizationStatus() == .notDetermined {
                _ = await NotificationManager.shared.requestPermission()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                now = Date()
                store.runMaintenance()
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
