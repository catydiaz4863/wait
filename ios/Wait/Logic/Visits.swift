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
        enum Kind: String, CaseIterable { case habit, store }

        let kind: Kind
        let after: TimeInterval
        let title: String
        let body: String
        /// For `.habit`: which habit "Log it" logs.
        let habitId: String?

        func id(for place: MyPlace) -> String { "\(Visits.idPrefix)\(place.id).\(kind.rawValue)" }
    }

    /// On arriving: what to say if I'm still here a little later.
    static func arrival(
        at place: MyPlace, habits: [Habit], loggedToday: Set<String>, lists: [ItemList], entries: [ListEntry]
    ) -> [Nudge] {
        var nudges: [Nudge] = []
        if place.mode == .ask, let habit = habit(for: place, in: habits), !loggedToday.contains(habit.id) {
            nudges.append(Nudge(
                kind: .habit, after: habitStay,
                title: "\(habit.emoji) At \(place.name)?",
                body: "Log \(habit.name) for today?",
                habitId: habit.id))
        }
        let toBuy = shopping(at: place, lists: lists, entries: entries)
        if !toBuy.isEmpty {
            nudges.append(Nudge(
                kind: .store, after: storeStay,
                title: "🛒 At \(place.store ?? place.name)",
                body: "Don't forget: " + PlanLinks.summary(toBuy, shown: 4),
                habitId: nil))
        }
        return nudges
    }

    /// On leaving: the habit to log for me, when the place logs on its own, I stayed
    /// long enough and it isn't logged yet today.
    static func autoLog(
        at place: MyPlace, stayed: TimeInterval, habits: [Habit], loggedToday: Set<String>
    ) -> Habit? {
        guard place.mode == .auto, stayed >= habitStay,
              let habit = habit(for: place, in: habits), !loggedToday.contains(habit.id) else { return nil }
        return habit
    }

    /// Open things on my shopping lists for this store ("Target", "H-E-B" = "HEB").
    static func shopping(at place: MyPlace, lists: [ItemList], entries: [ListEntry]) -> [ListEntry] {
        guard let store = place.store.map(simplified), !store.isEmpty else { return [] }
        let shoppingLists = Set(lists.filter { $0.kind == .shopping && $0.deletedAt == nil }.map(\.id))
        return entries.filter { entry in
            shoppingLists.contains(entry.listId) && !entry.isDone && entry.deletedAt == nil
                && entry.store.map(simplified) == store
        }
    }

    private static func habit(for place: MyPlace, in habits: [Habit]) -> Habit? {
        guard let id = place.habitId else { return nil }
        return habits.first { $0.id == id && $0.deletedAt == nil }
    }

    /// "H-E-B" → "heb", " Target " → "target".
    static func simplified(_ store: String) -> String {
        store.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
