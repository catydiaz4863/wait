import XCTest
import SwiftUI
@testable import Wait

/// Not a pass/fail test: times what a tab switch does with a few upcoming all-day plans
/// and with many (a tester with ~30 birthdays next year froze on every switch). Prints
/// "::warning::" lines so the numbers show up on the GitHub check.
@MainActor
final class TabSwitchTimingTests: XCTestCase {
    private final class Pick: ObservableObject {
        @Published var tab = 0
    }

    private struct Harness: View {
        @ObservedObject var pick: Pick
        let now: Date

        var body: some View {
            TabView(selection: $pick.tab) {
                HomeView(now: now).tabItem { Text("Home") }.tag(0)
                CalendarView(now: now).tabItem { Text("Calendar") }.tag(1)
                ListsView().tabItem { Text("Lists") }.tag(2)
                HabitsView(now: now).tabItem { Text("Habits") }.tag(3)
            }
            .environment(ItemStore.shared)
            .environment(SyncService.shared)
        }
    }

    private var added: [Item] = []

    override func tearDown() async throws {
        if !added.isEmpty { ItemStore.shared.delete(added) }
        added = []
    }

    private func report(_ text: String) {
        print("::warning::TIMING \(text)")
    }

    private func ms(_ block: () -> Void) -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        block()
        return (CFAbsoluteTimeGetCurrent() - start) * 1000
    }

    /// Ale's shape: open all-day plans spread over next year, plus some done ones.
    private func seed(open count: Int) {
        let store = ItemStore.shared
        let calendar = Calendar.current
        let base = calendar.date(from: DateComponents(year: 2027, month: 1, day: 3))!
        var items: [Item] = []
        for index in 0..<count {
            var item = Item(title: "Birthday \(index)")
            item.kind = .plan
            item.timePrecision = .day
            item.startAt = calendar.startOfDay(for: calendar.date(byAdding: .day, value: index * 11, to: base)!)
            items.append(item)
        }
        store.add(items)
        added += items
    }

    private func settle(_ host: UIViewController) {
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        host.view.layoutIfNeeded()
    }

    private func measure(label: String) {
        let store = ItemStore.shared
        let now = Date()
        let open = store.items.filter { $0.status == .open }.count

        // Pure logic that runs on redraws.
        let agenda = ms { _ = Agenda.build(from: store.items + store.phoneEvents, now: now) }
        let calendarItems = ms {
            let grid = MonthGrid(containing: now)
            _ = grid.itemsByDay(store.calendarItems(answers: []))
        }
        let reminders = ms { _ = NotificationPlanner.plan(items: store.items, now: now) }
        let reload = ms { store.reload() }
        report("\(label) open=\(open) items=\(store.items.count) agenda=\(Int(agenda))ms calendarItems=\(Int(calendarItems))ms reminders=\(Int(reminders))ms reload=\(Int(reload))ms")

        // A real TabView with the four tabs, switched like a finger would.
        let pick = Pick()
        let host = UIHostingController(rootView: Harness(pick: pick, now: now))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let first = ms { settle(host) }
        var switches: [String] = []
        for round in 0..<2 {
            for tab in [1, 2, 3, 0] {
                let took = ms {
                    pick.tab = tab
                    settle(host)
                }
                switches.append("r\(round)t\(tab)=\(Int(took))")
            }
        }
        report("\(label) firstRender=\(Int(first))ms switches: \(switches.joined(separator: " "))")
        window.isHidden = true
    }

    func testTabSwitchWithFewAndManyAllDayPlans() {
        seed(open: 4)
        measure(label: "few")
        seed(open: 27)
        measure(label: "many")
        seed(open: 90)
        measure(label: "lots")
    }

    /// The phone's calendar matched against my plans, which runs on every Home and Calendar redraw.
    func testPhoneCalendarMatching() {
        let calendar = Calendar.current
        let base = calendar.date(from: DateComponents(year: 2027, month: 1, day: 3))!
        func plans(_ count: Int) -> [Item] {
            (0..<count).map { index in
                var item = Item(title: "Cumpleaños de Persona \(index)")
                item.kind = .plan
                item.timePrecision = .day
                item.startAt = calendar.startOfDay(for: calendar.date(byAdding: .day, value: index * 11, to: base)!)
                return item
            }
        }
        func events(_ count: Int) -> [CalendarMirror.Event] {
            let start = calendar.startOfDay(for: Date())
            return (0..<count).map { index in
                let day = calendar.date(byAdding: .hour, value: index * 7, to: start)!
                return CalendarMirror.Event(id: "c\(index % 3)|e\(index)|\(index)", calendarId: "c\(index % 3)",
                                            title: "Evento número \(index) con amigos", start: day,
                                            end: day.addingTimeInterval(3600), isAllDay: index % 4 == 0)
            }
        }
        var prefs = CalendarMirror.Prefs()
        prefs.on = true
        let infos = (0..<3).map { CalendarMirror.Info(id: "c\($0)", title: "Cal \($0)", source: "Gmail", color: 0) }
        for (planCount, eventCount) in [(4, 20), (31, 20), (31, 80), (31, 250), (31, 600)] {
            let mine = plans(planCount), phone = events(eventCount)
            let took = ms {
                _ = CalendarMirror.items(phone, calendars: infos, prefs: prefs, schedules: [], mine: mine, calendar: calendar)
            }
            report("phone plans=\(planCount) events=\(eventCount) oneCall=\(String(format: "%.1f", took))ms")
        }
    }
}
