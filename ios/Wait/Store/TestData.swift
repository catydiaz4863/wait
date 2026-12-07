import Foundation
import GRDB

/// "Add sample stuff" in test mode: a realistic week to try features on, all
/// relative to now. Something for each part of the app: Up next, overdue and
/// today's to-dos, Pick 3, a trip, waiting on someone, money, a thing moved
/// twice already, lists, habits with history, memories.
enum TestData {
    @MainActor
    static func fill(_ store: ItemStore, now: Date = Date(), calendar: Calendar = .current) {
        guard store.isTesting else { return }  // never into my real data
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(offset)) ?? day(offset)
        }
        let soon = calendar.date(byAdding: .hour, value: 2, to: now).map {
            calendar.date(bySetting: .minute, value: 0, of: $0) ?? $0
        } ?? now

        func item(_ title: String, _ kind: Item.Kind = .task, must: Bool = false,
                  setup: (inout Item) -> Void = { _ in }) -> Item {
            var item = Item(title: title)
            item.kind = kind
            item.importance = must ? .must : .nice
            item.createdAt = day(-3)
            setup(&item)
            return item
        }
        func onDay(_ offset: Int) -> (inout Item) -> Void {
            { $0.timePrecision = .day; $0.startAt = day(offset) }
        }

        let landlord = item("Call landlord", setup: onDay(0))
        let items = [
            item("Dentist", .plan, must: true) {
                $0.timePrecision = .exact
                $0.startAt = soon
                $0.endAt = calendar.date(byAdding: .hour, value: 1, to: soon)
                $0.location = "Dr. Patel, 5th Ave"
                $0.firmness = .locked
            },
            landlord,
            item("Laundry") { $0.timePrecision = .partOfDay; $0.startAt = day(0); $0.partOfDay = .evening },
            item("Return library books", setup: onDay(-2)),
            item("Do taxes", must: true),
            item("Fix bike"),
            item("Pay Hannah back $40", .money, must: true, setup: onDay(2)),
            item("Email the school", setup: onDay(3)),
            item("Gym", .plan) { $0.timePrecision = .exact; $0.startAt = at(1, 7); $0.endAt = at(1, 8) },
            item("Brunch with Ana", .plan) {
                $0.timePrecision = .partOfDay
                $0.startAt = day(4)
                $0.partOfDay = .morning
                $0.people = ["Ana"]
            },
            item("Miami trip", .plan) { $0.timePrecision = .range; $0.startAt = day(10); $0.endAt = day(13) },
            item("Hear back from Mike about the job", .loop) {
                $0.status = .waiting
                $0.waitingOn = "Mike"
                $0.nextCheckAt = day(2)
            },
            item("Buy coffee") {
                $0.status = .done
                $0.completedAt = calendar.date(byAdding: .hour, value: -1, to: now)
            },
        ]
        store.add(items, detail: "sample")

        // Habits, created weeks ago, with history: one going well, one getting better, one new.
        let gym = Habit(name: "Gym", emoji: "🏋️", perWeek: 3, createdAt: day(-35), updatedAt: day(-35))
        let plants = Habit(name: "Water the plants", emoji: "🪴", perWeek: 7, createdAt: day(-28), updatedAt: day(-28))
        let read = Habit(name: "Read", emoji: "📖", perWeek: 3, createdAt: day(-2), updatedAt: day(-2))
        let gymDays = [-34, -32, -30, -27, -26, -23, -20, -18, -16, -13, -11, -9, -6, -4, -2]
        let plantDays = [-27, -25, -21, -20, -18, -14, -13, -12, -10, -7, -6, -5, -4, -3, -1]

        store.write { db in
            // Moved twice already: the next move asks "Move it / Drop it / Leave it".
            for daysAgo in [6, 3] {
                try ItemEvent(itemId: landlord.id, kind: .rescheduled, at: day(-daysAgo)).insert(db)
            }
            for habit in [gym, plants, read] { try habit.insert(db) }
            for (habit, offsets) in [(gym, gymDays), (plants, plantDays)] {
                for offset in offsets {
                    let key = Habits.dayKey(day(offset), calendar: calendar)
                    try HabitCheck(habitId: habit.id, day: key, now: day(offset)).insert(db)
                }
            }
        }

        let groceries = store.createList(name: "Groceries", kind: .shopping)
        for (text, shop) in [("Eggs", nil), ("Conditioner", "Target"), ("Oat milk", nil)] as [(String, String?)] {
            _ = store.addEntry(text, to: groceries, store: shop)
        }
        let restaurants = store.createList(name: "Restaurants to try", kind: .places)
        _ = store.addEntry("Ramen Ishida", to: restaurants, note: "Ana recommended it")
        _ = store.addEntry("Lucia's", to: restaurants, note: "great brunch")

        _ = store.remember("Ana is their sister", category: .people)
        _ = store.remember("Works 9-5 on weekdays", category: .routine)
    }
}
