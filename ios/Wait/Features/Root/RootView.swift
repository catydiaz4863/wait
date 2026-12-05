import SwiftUI

/// The three tabs, plus the "app woke up" housekeeping they all share.
struct RootView: View {
    enum Tab: Hashable {
        case home, calendar, todos
    }

    @Environment(ItemStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: Tab = .home
    @State private var now = Date()

    var body: some View {
        TabView(selection: $tab) {
            HomeView(now: now, showTodos: { tab = .todos })
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Tab.home)
            CalendarView(now: now)
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(Tab.calendar)
            TodosView(now: now)
                .tabItem { Label("To-dos", systemImage: "checklist") }
                .tag(Tab.todos)
        }
        .tint(Theme.accent)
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
