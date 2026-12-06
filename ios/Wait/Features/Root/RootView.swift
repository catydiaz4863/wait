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
