import Foundation

/// One-time offers that show a hidden feature right when it's useful ("Tag HEB so your
/// list pops up there?"). At most one new offer a day, and never again once answered
/// (Yes or Not now). Kept on this phone.
enum Offers {
    static let answeredKey = "offersAnswered"
    static let shownDayKey = "offerShownDay"
    static let shownWhatKey = "offerShownWhat"

    /// Whether `key` may show today: not answered, and no other offer has shown today.
    static func available(_ key: String, now: Date = Date(), calendar: Calendar = .current,
                          defaults: UserDefaults = .standard) -> Bool {
        if answered(defaults).contains(key) { return false }
        let today = Habits.dayKey(now, calendar: calendar)
        guard defaults.string(forKey: shownDayKey) == today else { return true }
        return defaults.string(forKey: shownWhatKey) == key
    }

    /// It's on screen today (so nothing else offers today).
    static func noteShown(_ key: String, now: Date = Date(), calendar: Calendar = .current,
                          defaults: UserDefaults = .standard) {
        defaults.set(Habits.dayKey(now, calendar: calendar), forKey: shownDayKey)
        defaults.set(key, forKey: shownWhatKey)
    }

    /// Yes or Not now: never again.
    static func answer(_ key: String, defaults: UserDefaults = .standard) {
        var keys = answered(defaults)
        keys.insert(key)
        defaults.set(Array(keys), forKey: answeredKey)
    }

    /// Answered already (Yes or Not now).
    static func answered(_ key: String, defaults: UserDefaults = .standard) -> Bool {
        answered(defaults).contains(key)
    }

    private static func answered(_ defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: answeredKey) ?? [])
    }
}

/// "Want wait. to notice when you're at Planet Fitness?": a place worth tagging in My
/// places, from a habit's place, a shopping list's store, or a plan coming up.
struct PlaceOffer: Equatable, Identifiable {
    let name: String
    let emoji: String
    /// The real spot, when known (else the editor searches for the name).
    let place: Place?
    let habitId: String?
    let store: String?
    let line: String

    var id: String { "tag-" + Visits.simplified(name) }

    /// The first place worth offering that isn't tagged yet (and wasn't answered).
    static func next(
        habits: [Habit], lists: [ItemList], items: [Item], places: [MyPlace],
        now: Date, calendar: Calendar, isAvailable: (String) -> Bool = { Offers.available($0) }
    ) -> PlaceOffer? {
        candidates(habits: habits, lists: lists, items: items, places: places, now: now, calendar: calendar)
            .first { isAvailable($0.id) }
    }

    static func candidates(
        habits: [Habit], lists: [ItemList], items: [Item], places: [MyPlace], now: Date, calendar: Calendar
    ) -> [PlaceOffer] {
        func tagged(_ name: String) -> Bool { places.contains { Visits.matches($0, store: name) } }
        var found: [PlaceOffer] = []

        // A habit done somewhere: the gym.
        for habit in habits where habit.deletedAt == nil {
            guard let name = habit.whereName, !tagged(name),
                  !places.contains(where: { $0.habitId == habit.id }) else { continue }
            found.append(PlaceOffer(
                name: name, emoji: habit.emoji, place: habit.place, habitId: habit.id, store: nil,
                line: "Want wait. to notice when you're at \(name)? It'll ask to log \(habit.name)."))
        }
        // A store on a shopping list.
        for list in lists where list.deletedAt == nil && !(list.stores ?? []).isEmpty {
            for store in Visits.untagged(list, places: places) {
                found.append(PlaceOffer(
                    name: store, emoji: "🛒", place: nil, habitId: nil, store: store,
                    line: "Tag \(store) so your \(list.name) list pops up when you're there?"))
            }
        }
        // A plan or to-do at a real place, today or tomorrow.
        let soon = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now
        for item in items where item.deletedAt == nil && item.status == .open {
            guard let place = item.place, let start = item.startAt, start >= now, start < soon,
                  !tagged(place.name), !places.contains(where: { Visits.isAt($0, item: item) }) else { continue }
            found.append(PlaceOffer(
                name: place.name, emoji: "📍", place: place, habitId: nil, store: nil,
                line: "Tag \(place.name) so wait. can remind you about things there?"))
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    /// Real places these items are at that aren't tagged yet (for the chat's "📍 Tag" button).
    static func forItems(_ items: [Item], places: [MyPlace]) -> [PlaceOffer] {
        var seen = Set<String>()
        return items.compactMap { item -> PlaceOffer? in
            guard let place = item.place, !place.name.isEmpty,
                  !places.contains(where: { Visits.isAt($0, item: item) }) else { return nil }
            return PlaceOffer(name: place.name, emoji: "📍", place: place, habitId: nil, store: nil,
                              line: "Tag \(place.name) so wait. can remind you about things there?")
        }
        .filter { seen.insert($0.id).inserted }
    }

    /// The My places entry to start the editor from.
    var suggestion: MyPlace? {
        guard let place else { return nil }
        return MyPlace(name: name, emoji: emoji, place: place, habitId: habitId, store: store)
    }
}
