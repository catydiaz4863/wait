import Foundation
import GRDB

/// "Add sample stuff" in test mode: a realistic week to try features on, all
/// relative to now. Something for each part of the app: Up next, overdue and
/// today's to-dos, things already done today (for the evening debrief), Pick 3,
/// a trip with a packing list, repeats, waiting on someone, money, a thing moved
/// twice already, lists (places with kinds, been and loved, for suggestions),
/// habits with history, memories including tastes, weeks of done plans with
/// routines in them (for Patterns), weekend work hours, and pretend friends (see
/// DemoFriends): a plan and a list shared with them, an invite, and to-dos both ways.
/// Made for trying things out, App Review, screenshots and videos. All made up.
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
            item("Pay Priya back $40", .money, must: true, setup: onDay(2)),
            item("Email the school", setup: onDay(3)),
            item("Gym", .plan) { $0.timePrecision = .exact; $0.startAt = at(1, 7); $0.endAt = at(1, 8) },
            item("Brunch with Maya", .plan) {
                $0.timePrecision = .partOfDay
                $0.startAt = day(4)
                $0.partOfDay = .morning
                $0.people = ["Maya"]
            },
            item("Miami trip", .plan) { $0.timePrecision = .range; $0.startAt = day(10); $0.endAt = day(13) },
            item("Hear back from Leo about the job", .loop) {
                $0.status = .waiting
                $0.waitingOn = "Leo"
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
            item("Reply to Maya's texts") {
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
            item("Date night with Diego", .plan) {
                $0.timePrecision = .partOfDay
                $0.startAt = day(2)
                $0.partOfDay = .evening
                $0.people = ["Diego"]
            },
            item("Coffee with Leo", .plan) {
                $0.timePrecision = .partOfDay
                $0.startAt = day(5)
                $0.partOfDay = .morning
                $0.people = ["Leo"]
            },
            item("Haircut", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(3, 16)
                $0.endAt = at(3, 17)
                $0.location = "Salon on Elm"
            },
            item("Get a gift for Maya's birthday", setup: onDay(8)),
        ]
        // Weeks of history, so Patterns has routines to find: dinner then drinks with
        // Diego, brunch with Maya every 2 weeks (the next one is above), cleaning on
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
            happened("Dinner at Blue Harbor", -26, 19, people: ["Diego"]),
            happened("Drinks at The Copper Fox", -26, 21, 30, people: ["Diego"]),
            happened("Dinner at Pizzeria Fiore", -19, 19, 30, people: ["Diego"]),
            happened("Cocktails", -19, 22, people: ["Diego"]),
            happened("Dinner with Diego", -5, 20, people: ["Diego"]),
            happened("Drinks", -5, 22, people: ["Diego"]),
            happened("Brunch with Maya", -38, 11, people: ["Maya"]),
            happened("Brunch with Maya", -24, 11, people: ["Maya"]),
            happened("Brunch with Maya", -10, 11, 30, people: ["Maya"]),
            happened("Clean the apartment", -16, 10, kind: .task),
            happened("Clean the apartment", -9, 11, kind: .task),
            happened("Clean the apartment", -2, 10, kind: .task),
        ]
        // School and work: classes and labs on the calendar, deadlines with work
        // sessions (one already done), one due tonight and one late. See Deadlines.
        func weekday(_ offset: Int) -> Int { calendar.component(.weekday, from: day(offset)) }
        func due(_ offset: Int, _ hour: Int = 23, _ minute: Int = 59) -> (inout Item) -> Void {
            { $0.dueAt = at(offset, hour, minute) }
        }
        let quiz = item("Bio: Ch. 12 quiz", must: true) { due(4)(&$0); $0.area = .school }
        let report = item("Quarterly report", must: true) { due(5, 17)(&$0); $0.area = .work }
        let studyForExam = item("Bio: Study for Exam 2", must: true) { due(9, 9)(&$0); $0.area = .school }
        let school = [
            item("Biology", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(1, 9)
                $0.endAt = at(1, 10, 15)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Science Hall 204"
                $0.repeatRule = RepeatRule(unit: .week, weekdays: [weekday(1), weekday(3)].sorted())
            },
            item("Lab", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(2, 7)
                $0.endAt = at(2, 15)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Science Hall 012"
                $0.repeatRule = RepeatRule(unit: .week)
            },
            quiz,
            item("Stats: Problem set", must: true) { due(6)(&$0); $0.area = .school },
            item("Stats: Discussion post", must: true) { due(0)(&$0); $0.area = .school },
            item("Stats: Lab write-up", must: true) { due(-1)(&$0); $0.area = .school },
            item("Stats", .plan) {
                $0.timePrecision = .exact
                $0.startAt = at(2, 16)
                $0.endAt = at(2, 18)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Math Building 110"
                $0.note = "Code: STAT 3320\nProf: Dr. Patel"
                $0.repeatRule = RepeatRule(unit: .week)
            },
            // An exam from the syllabus: the exam itself, and studying for it with sessions.
            item("Bio: Exam 2", .plan, must: true) {
                $0.timePrecision = .exact
                $0.startAt = at(9, 9)
                $0.endAt = at(9, 10, 30)
                $0.firmness = .locked
                $0.area = .school
                $0.location = "Science Hall 204"
            },
            studyForExam,
            report,
            // Two Bio quizzes turned in late: Home offers to give Bio more time.
            item("Bio: Ch. 10 quiz", must: true) {
                due(-12)(&$0)
                $0.area = .school
                $0.status = .done
                $0.completedAt = at(-11, 10)
            },
            item("Bio: Ch. 11 quiz", must: true) {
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
        groceries.stores = ["Fresh-Mart", "Costco", "Target"]
        store.update(groceries)
        for text in ["Eggs", "Conditioner", "Oat milk", "Tortillas", "Electrolyte drink", "Dish soap"] {
            _ = store.addEntry(text, to: groceries)
        }

        // Places with kinds (from Apple Maps), some been to, some loved: what
        // suggestions work from. Made-up places around downtown Riverton.
        let restaurants = store.createList(name: "Restaurants to try", kind: .places)
        struct Spot {
            let name, address, kind: String
            let lat, lon: Double
            var note: String? = nil
            var been = false
            var loved = false
        }
        let spots = [
            Spot(name: "Ramen Kiko", address: "401 E 6th St, Riverton", kind: "restaurant",
                 lat: 30.2672, lon: -87.7390, note: "Maya recommended it"),
            Spot(name: "Marlowe's", address: "1200 S Maple Blvd, Riverton", kind: "café",
                 lat: 30.2545, lon: -87.7638, note: "great brunch, the chilaquiles", been: true, loved: true),
            Spot(name: "Blue Harbor", address: "2300 E Harbor St, Riverton", kind: "restaurant",
                 lat: 30.2560, lon: -87.7189, note: "ceviche and aguachile", been: true, loved: true),
            Spot(name: "The Copper Fox", address: "710 Union St, Riverton", kind: "bar",
                 lat: 30.2690, lon: -87.7360, note: "cocktails, open till 2"),
            Spot(name: "Sugar Moon Bakery", address: "1806 E 12th St, Riverton", kind: "bakery",
                 lat: 30.2730, lon: -87.7210, note: "conchas"),
            Spot(name: "Blue Door Coffee", address: "905 W 29th St, Riverton", kind: "café",
                 lat: 30.2950, lon: -87.7470, note: "quiet, good for working"),
            Spot(name: "Taquería La Palma", address: "3100 S Elm Ave, Riverton", kind: "restaurant",
                 lat: 30.2400, lon: -87.7520, been: true),
            Spot(name: "Pizzeria Fiore", address: "1500 W Park Ln, Riverton", kind: "restaurant",
                 lat: 30.3530, lon: -87.7340, note: "Diego's pick"),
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
        _ = store.addEntry("Candle from the market", to: gifts, note: "for Maya")
        _ = store.addEntry("Vinyl record", to: gifts, note: "for Diego, he likes old soul")
        let movies = store.createList(name: "Movies to watch", kind: .ideas, icon: "film")
        for text in ["Past Lives", "The one Leo mentioned"] {
            _ = store.addEntry(text, to: movies)
        }

        _ = store.remember("Maya is their sister", category: .people)
        _ = store.remember("Diego is their boyfriend", category: .people)
        _ = store.remember("Leo is their coworker", category: .people)
        _ = store.remember("Works at the bookstore on weekends", category: .routine)
        _ = store.remember("Gym Monday, Wednesday and Friday mornings", category: .routine)
        _ = store.remember("Loves seafood", category: .likes)
        _ = store.remember("Loves the chilaquiles at Marlowe's", category: .likes)
        _ = store.remember("Doesn't like crowded brunch spots", category: .likes)
        _ = store.remember("Maya is vegetarian", category: .people)

        // Work hours: a weekend job, so the calendar shows its bands.
        store.save(Schedule(name: "Bookstore", area: .work, kind: .weekly, week: [
            Schedule.DayHours(weekday: 6, start: 17 * 60, end: 21 * 60),
            Schedule.DayHours(weekday: 7, start: 10 * 60, end: 16 * 60),
            Schedule.DayHours(weekday: 1, start: 10 * 60, end: 16 * 60),
        ]))

        // Pretend friends, and what we share.
        DemoFriends.shared.reset(now: now, calendar: calendar)
        let me = Share.Member(id: "me", name: "Cat", status: "going", me: true)
        let maya = Share.Member(id: DemoFriends.maya, name: "Maya", status: "going", me: false)
        let sam = Share.Member(id: DemoFriends.sam, name: "Diego", status: "going", me: false)
        if let brunch = store.items.first(where: { $0.title == "Brunch with Maya" && $0.status == .open }) {
            store.sharedFromHere(Share(
                id: brunch.id, kind: .event, createdBy: "me", myStatus: "going", members: [me, maya],
                nudgesForMe: [Share.NudgeForMe(from: DemoFriends.maya, fromName: "Maya", minutesBefore: [24 * 60])],
                myNudges: [Share.MyNudge(to: DemoFriends.maya, sent: 1, minutesBefore: [60])],
                event: SharedEvent(brunch), listName: nil))
        }
        store.sharedFromHere(Share(
            id: groceries.id, kind: .list, createdBy: "me", myStatus: "going", members: [me, sam],
            nudgesForMe: [], myNudges: [], event: nil, listName: groceries.name))
        // Maya invited me to trivia: it shows on Home until I answer.
        let trivia = item("🧠 Trivia night", .plan) {
            $0.timePrecision = .exact
            $0.startAt = at(3, 20)
            $0.endAt = at(3, 22)
            $0.location = "The Copper Fox"
            $0.people = ["Maya"]
        }
        store.sharedFromHere(Share(
            id: trivia.id, kind: .event, createdBy: DemoFriends.maya, myStatus: "invited",
            members: [maya, Share.Member(id: "me", name: "Cat", status: "invited", me: true)],
            nudgesForMe: [], myNudges: [], event: SharedEvent(trivia), listName: nil))
        Task { await Friends.shared.load() }
    }
}
