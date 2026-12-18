import Foundation

/// What wait. does when I'm at one of my places. Driving past never counts: a
/// nudge is planned on arrival and cancelled if I leave before it's due; an
/// automatic log happens only when I leave after a real stay. Pure, unit-tested.
enum Visits {
    /// How long counts as "went to the gym".
    static let habitStay: TimeInterval = 20 * 60
    /// How long counts as "in the store".
    static let storeStay: TimeInterval = 3 * 60
    /// Notification ids start with this (not "wait.", which the planner owns).
    static let idPrefix = "visit."

    struct Nudge: Equatable {
        enum Kind: String, CaseIterable { case habit, store, task }

        let kind: Kind
        let after: TimeInterval
        let title: String
        let body: String
        /// For `.habit`: which habit "Log it" logs.
        let habitId: String?
        /// For `.task` with one thing to do here: Done / Not now act on it.
        var itemId: String? = nil

        func id(for place: MyPlace) -> String { "\(Visits.idPrefix)\(place.id).\(kind.rawValue)" }
    }

    /// On arriving: what to say if I'm still here a little later.
    static func arrival(
        at place: MyPlace, habits: [Habit], loggedToday: Set<String>, lists: [ItemList], entries: [ListEntry],
        items: [Item] = [], now: Date = Date(), calendar: Calendar = .current
    ) -> [Nudge] {
        var nudges: [Nudge] = []
        if place.mode == .ask, let habit = habit(for: place, in: habits), !loggedToday.contains(habit.id) {
            nudges.append(Nudge(
                kind: .habit, after: place.habitStay,
                title: "\(habit.emoji) At \(place.name)?",
                body: "Log \(habit.name) for today?",
                habitId: habit.id))
        }
        let toBuy = shopping(at: place, lists: lists, entries: entries)
        // Things to do here ("pick up curbside at HEB"): a reminder, never checked off for
        // me (I might be here for something else). The list rides along in the same one.
        let here = tasks(at: place, items: items, now: now, calendar: calendar)
        if !here.isEmpty {
            var body = here.prefix(3).map(\.title).joined(separator: " · ")
            if here.count > 3 { body += " +\(here.count - 3)" }
            if !toBuy.isEmpty { body += "\nYour list: " + PlanLinks.summary(toBuy, shown: 3) }
            nudges.append(Nudge(
                kind: .task, after: storeStay,
                title: "\(toBuy.isEmpty ? "📍" : "🛒") At \(storeName(for: place, lists: lists))",
                body: body, habitId: nil, itemId: here.count == 1 ? here[0].id : nil))
        } else if !toBuy.isEmpty {
            nudges.append(Nudge(
                kind: .store, after: storeStay,
                title: "🛒 At \(storeName(for: place, lists: lists))",
                body: "Don't forget: " + PlanLinks.summary(toBuy, shown: 4),
                habitId: nil))
        }
        return nudges
    }

    /// Open to-dos and plans tied to this place, for today or with no day (not ones for later).
    static func tasks(at place: MyPlace, items: [Item], now: Date, calendar: Calendar) -> [Item] {
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return items.filter { item in
            guard item.deletedAt == nil, item.status == .open || item.status == .waiting,
                  item.kind == .task || item.kind == .plan else { return false }
            if let start = item.startAt, start >= endOfToday { return false }
            // Something from days ago I never answered is let go: it doesn't follow me here.
            if Missed.isLetGo(item, now: now, calendar: calendar) { return false }
            return isAt(place, item: item)
        }
    }

    /// The item's place is this one: within about 150 m, or the same name.
    static func isAt(_ place: MyPlace, item: Item) -> Bool {
        if let spot = item.place {
            let dLat = (spot.latitude - place.place.latitude) * 111_000
            let dLon = (spot.longitude - place.place.longitude) * 111_000 * cos(place.place.latitude * .pi / 180)
            if (dLat * dLat + dLon * dLon).squareRoot() < 150 { return true }
        }
        let names = [item.place?.name, item.location].compactMap { $0 }
        return names.contains { matches(place, store: $0) }
    }

    /// Within about 150 m.
    static func isNear(_ a: Place, _ b: Place) -> Bool {
        let dLat = (a.latitude - b.latitude) * 111_000
        let dLon = (a.longitude - b.longitude) * 111_000 * cos(b.latitude * .pi / 180)
        return (dLat * dLat + dLon * dLon).squareRoot() < 150
    }

    /// On leaving: the habit to log for me, when the place logs on its own, I stayed
    /// long enough and it isn't logged yet today.
    static func autoLog(
        at place: MyPlace, stayed: TimeInterval, habits: [Habit], loggedToday: Set<String>
    ) -> Habit? {
        guard place.mode == .auto, stayed >= place.habitStay,
              let habit = habit(for: place, in: habits), !loggedToday.contains(habit.id) else { return nil }
        return habit
    }

    /// What to buy here: everything still open on the lists that have this store
    /// (any item, wherever I meant to get it), plus older entries that named this store.
    static func shopping(at place: MyPlace, lists: [ItemList], entries: [ListEntry]) -> [ListEntry] {
        let live = lists.filter { $0.deletedAt == nil }
        let whole = Set(live.filter { list in
            (list.stores ?? []).contains { matches(place, store: $0) }
        }.map(\.id))
        let shoppingLists = Set(live.filter { $0.kind == .shopping }.map(\.id))
        let named = place.store.map(simplified) ?? ""
        return entries.filter { entry in
            guard !entry.isDone, entry.deletedAt == nil else { return false }
            if whole.contains(entry.listId) { return true }
            return !named.isEmpty && shoppingLists.contains(entry.listId) && entry.store.map(simplified) == named
        }
    }

    /// Whether one of my places is this store: "Fresh-Mart" matches my "FreshMart on Maple" and a
    /// Maps place called "Fresh-Mart".
    static func matches(_ place: MyPlace, store: String) -> Bool {
        let wanted = simplified(store)
        guard !wanted.isEmpty else { return false }
        return [place.store, place.name, place.place.name].compactMap { $0 }.contains { name in
            let have = simplified(name)
            guard !have.isEmpty else { return false }
            if have == wanted { return true }
            // "FreshMart on Maple" is Fresh-Mart; but a 1-2 letter name is too short to guess from.
            return min(have.count, wanted.count) >= 3 && (have.hasPrefix(wanted) || wanted.hasPrefix(have))
        }
    }

    /// "Fresh-Mart": the list's name for this store if one has it, else what I called the place.
    static func storeName(for place: MyPlace, lists: [ItemList]) -> String {
        lists.lazy.filter { $0.deletedAt == nil }.flatMap { $0.stores ?? [] }
            .first { matches(place, store: $0) } ?? place.store ?? place.name
    }

    /// The list's stores I haven't tagged in My places yet (so they can't be noticed).
    static func untagged(_ list: ItemList, places: [MyPlace]) -> [String] {
        (list.stores ?? []).filter { store in !places.contains { matches($0, store: store) } }
    }

    private static func habit(for place: MyPlace, in habits: [Habit]) -> Habit? {
        guard let id = place.habitId else { return nil }
        return habits.first { $0.id == id && $0.deletedAt == nil }
    }

    /// "Fresh-Mart" → "freshmart", " Target " → "target".
    static func simplified(_ store: String) -> String {
        store.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
