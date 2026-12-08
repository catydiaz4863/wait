import Foundation
import GRDB

/// "Add sample stuff" in test mode: a realistic week to try features on, all
/// relative to now. Something for each part of the app: Up next, overdue and
/// today's to-dos, things already done today (for the evening debrief), Pick 3,
/// a trip with a packing list, repeats, waiting on someone, money, a thing moved
/// twice already, lists (places with kinds, been and loved, for suggestions),
/// habits with history, memories including tastes, and weeks of done plans with
/// routines in them (for Patterns).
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
            // Already done today: something to talk about in the evening debrief.
            item("Grocery run") {
                $0.timePrecision = .day
                $0.startAt = day(0)
                $0.status = .done
                $0.completedAt = calendar.date(byAdding: .hour, value: -3, to: now)
            },
            item("Reply to Ana's texts") {
                $0.status = .done
                $0.completedAt = calendar.date(byAdding: .minute, value: -30, to: now)
            },
            item("Call mom", setup: onDay(-1)),
            item("Pick up dry cleaning") { $0.timePrecision = .partOfDay; $0.startAt = day(0); $0.partOfDay = .afternoon },
            item("Book the Miami hotel", must: true, setup: onDay(2)),
            item("Renew car registration", must: true, setup: onDay(6)),
            item("Take out the trash") {
                $0.timePrecision = .partOfDay
                $0.startAt = day(1)
                $0.partOfDay = .evening
                $0.repeatRule = RepeatRule(unit: .week)
            },
            item("Pay rent", .money, must: true) {
                $0.timePrecision = .day
                $0.startAt = day(5)
                $0.repeatRule = RepeatRule(unit: .month)
            },
            // Vague plans with no place: the chat (and these) suggest from my lists.
            item("Date night with Angel", .plan) {
                $0.timePrecision = .partOfDay
                $0.startAt = day(2)
                $0.partOfDay = .evening
                $0.people = ["Angel"]
            },
            item("Coffee with Mike", .plan) {
                $0.timePrecision = .partOfDay
                $0.startAt = day(5)
                $0.partOfDay = .morning
                $0.people = ["Mike"]
            },
            item("Haircut", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(3, 16)
                $0.endAt = at(3, 17)
                $0.location = "Salon on Congress"
            },
            item("Get a gift for Ana's birthday", setup: onDay(8)),
        ]
        // Weeks of history, so Patterns has routines to find: dinner then drinks with
        // Angel, brunch with Ana every 2 weeks (the next one is above), cleaning on
        // the same weekday.
        func happened(_ title: String, _ offset: Int, _ hour: Int, _ minute: Int = 0,
                      kind: Item.Kind = .plan, people: [String]? = nil) -> Item {
            item(title, kind) {
                if kind == .plan {
                    $0.timePrecision = .exact
                    $0.startAt = at(offset, hour, minute)
                    $0.endAt = at(offset, hour + 1, minute)
                }
                $0.people = people
                $0.status = .done
                $0.completedAt = at(offset, hour + 1, minute)
                $0.createdAt = day(offset - 3)
            }
        }
        let history = [
            happened("Dinner at Los Mariscos", -26, 19, people: ["Angel"]),
            happened("Drinks at The Night Owl", -26, 21, 30, people: ["Angel"]),
            happened("Dinner at Pizzeria Nonna", -19, 19, 30, people: ["Angel"]),
            happened("Cocktails", -19, 22, people: ["Angel"]),
            happened("Dinner with Angel", -5, 20, people: ["Angel"]),
            happened("Drinks", -5, 22, people: ["Angel"]),
            happened("Brunch with Ana", -38, 11, people: ["Ana"]),
            happened("Brunch with Ana", -24, 11, people: ["Ana"]),
            happened("Brunch with Ana", -10, 11, 30, people: ["Ana"]),
            happened("Clean the apartment", -16, 10, kind: .task),
            happened("Clean the apartment", -9, 11, kind: .task),
            happened("Clean the apartment", -2, 10, kind: .task),
        ]
        // School and work: classes and clinicals on the calendar, deadlines with work
        // sessions (one already done), one due tonight and one late. See Deadlines.
        func weekday(_ offset: Int) -> Int { calendar.component(.weekday, from: day(offset)) }
        func due(_ offset: Int, _ hour: Int = 23, _ minute: Int = 59) -> (inout Item) -> Void {
            { $0.dueAt = at(offset, hour, minute) }
        }
        let quiz = item("Pharm: Ch. 12 quiz", must: true) { due(4)(&$0); $0.area = .school }
        let report = item("Quarterly report", must: true) { due(5, 17)(&$0); $0.area = .work }
        let studyForExam = item("Pharm: Study for Exam 2", must: true) { due(9, 9)(&$0); $0.area = .school }
        let school = [
            item("Pharmacology", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(1, 9)
                $0.endAt = at(1, 10, 15)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Health Sciences 204"
                $0.repeatRule = RepeatRule(unit: .week, weekdays: [weekday(1), weekday(3)].sorted())
            },
            item("Clinicals", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(2, 7)
                $0.endAt = at(2, 15)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "St. David's Medical Center"
                $0.repeatRule = RepeatRule(unit: .week)
            },
            quiz,
            item("Med-Surg: Care plan", must: true) { due(6)(&$0); $0.area = .school },
            item("Med-Surg: Discussion post", must: true) { due(0)(&$0); $0.area = .school },
            item("Med-Surg: Lab write-up", must: true) { due(-1)(&$0); $0.area = .school },
            item("Med-Surg", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(2, 16)
                $0.endAt = at(2, 18)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Nursing Building 110"
                $0.note = "Code: NURS 3320\nProf: Dr. Kim"
                $0.repeatRule = RepeatRule(unit: .week)
            },
            // An exam from the syllabus: the exam itself, and studying for it with sessions.
            item("Pharm: Exam 2", .plan, must: true) {
                $0.timePrecision = .exact
                $0.startAt = at(9, 9)
                $0.endAt = at(9, 10, 30)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Health Sciences 204"
            },
            studyForExam,
            report,
            // Two Pharm quizzes turned in late: Home offers to give Pharm more time.
            item("Pharm: Ch. 10 quiz", must: true) {
                due(-12)(&$0)
                $0.area = .school
                $0.status = .done
                $0.completedAt = at(-11, 10)
            },
            item("Pharm: Ch. 11 quiz", must: true) {
                due(-5)(&$0)
                $0.area = .school
                $0.status = .done
                $0.completedAt = at(-4, 9)
            },
            item("Team meeting", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(1, 14)
                $0.endAt = at(1, 15)
                $0.area = .work
            },
            item(Deadlines.sessionTitle(for: quiz), must: true) {
                $0.timePrecision = .exact
                $0.startAt = at(-1, 18)
                $0.endAt = at(-1, 19)
                $0.area = .school
                $0.sessionFor = quiz.id
                $0.status = .done
                $0.completedAt = at(-1, 19)
            },
        ]
        store.add(items + history + school, detail: "sample")
        store.planSessions(for: quiz, count: 2, now: now, calendar: calendar)
        store.planSessions(for: report, count: 2, now: now, calendar: calendar)
        store.planSessions(for: studyForExam, count: 3, minutes: 90, now: now, calendar: calendar)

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

        // At any of these stores the whole list comes up, once the store is in My places
        // (sample data doesn't tag places, so each shows "Add to My places").
        var groceries = store.createList(name: "Groceries", kind: .shopping)
        groceries.stores = ["H-E-B", "Costco", "Target"]
        store.update(groceries)
        for text in ["Eggs", "Conditioner", "Oat milk", "Tortillas", "Electrolyte drink", "Dish soap"] {
            _ = store.addEntry(text, to: groceries)
        }

        // Places with kinds (from Apple Maps), some been to, some loved: what
        // suggestions work from. Made-up places around downtown Austin.
        let restaurants = store.createList(name: "Restaurants to try", kind: .places)
        struct Spot {
            let name, address, kind: String
            let lat, lon: Double
            var note: String? = nil
            var been = false
            var loved = false
        }
        let spots = [
            Spot(name: "Ramen Ishida", address: "401 E 6th St, Austin", kind: "restaurant",
                 lat: 30.2672, lon: -97.7390, note: "Ana recommended it"),
            Spot(name: "Lucia's", address: "1200 S Lamar Blvd, Austin", kind: "café",
                 lat: 30.2545, lon: -97.7638, note: "great brunch, the chilaquiles", been: true, loved: true),
            Spot(name: "Los Mariscos", address: "2300 E Cesar Chavez St, Austin", kind: "restaurant",
                 lat: 30.2560, lon: -97.7189, note: "ceviche and aguachile", been: true, loved: true),
            Spot(name: "The Night Owl", address: "710 Red River St, Austin", kind: "bar",
                 lat: 30.2690, lon: -97.7360, note: "cocktails, open till 2"),
            Spot(name: "Sugar Moon Bakery", address: "1806 E 12th St, Austin", kind: "bakery",
                 lat: 30.2730, lon: -97.7210, note: "conchas"),
            Spot(name: "Blue Door Coffee", address: "905 W 29th St, Austin", kind: "café",
                 lat: 30.2950, lon: -97.7470, note: "quiet, good for working"),
            Spot(name: "Taquería El Güero", address: "3100 S Congress Ave, Austin", kind: "restaurant",
                 lat: 30.2400, lon: -97.7520, been: true),
            Spot(name: "Pizzeria Nonna", address: "1500 W Anderson Ln, Austin", kind: "restaurant",
                 lat: 30.3530, lon: -97.7340, note: "Angel's pick"),
        ]
        for spot in spots {
            guard var entry = store.addEntry(spot.name, to: restaurants, note: spot.note) else { continue }
            entry.place = Place(name: spot.name, address: spot.address, latitude: spot.lat, longitude: spot.lon,
                                category: spot.kind)
            if spot.been {
                entry.isDone = true
                entry.doneAt = day(-9)
            }
            if spot.loved { entry.lovedAt = day(-9) }
            store.update(entry)
        }

        let packing = store.createList(name: "Packing for Miami", kind: .packing)
        for text in ["Sunscreen", "Swimsuit", "Phone charger", "Sunglasses"] {
            _ = store.addEntry(text, to: packing)
        }
        let gifts = store.createList(name: "Gift ideas", kind: .ideas, icon: "gift")
        _ = store.addEntry("Candle from the market", to: gifts, note: "for Ana")
        _ = store.addEntry("Vinyl record", to: gifts, note: "for Angel, he likes old soul")
        let movies = store.createList(name: "Movies to watch", kind: .ideas, icon: "film")
        for text in ["Past Lives", "The one Mike mentioned"] {
            _ = store.addEntry(text, to: movies)
        }

        _ = store.remember("Ana is their sister", category: .people)
        _ = store.remember("Angel is their boyfriend", category: .people)
        _ = store.remember("Mike is their coworker", category: .people)
        _ = store.remember("Works 9-5 on weekdays", category: .routine)
        _ = store.remember("Gym Monday, Wednesday and Friday mornings", category: .routine)
        _ = store.remember("Loves seafood", category: .likes)
        _ = store.remember("Loves the chilaquiles at Lucia's", category: .likes)
        _ = store.remember("Doesn't like crowded brunch spots", category: .likes)
        _ = store.remember("Ana is vegetarian", category: .people)
    }
}
