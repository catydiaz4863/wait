import Foundation

/// A place I tagged so wait. notices when I'm there: "🏋️ Gym", "🛒 Target on Maple".
/// Only these are ever watched (Settings → Location → My places). Kept on this
/// phone only: never backed up, never sent anywhere.
struct MyPlace: Identifiable, Equatable, Codable {
    enum Mode: String, Codable, CaseIterable {
        /// "🏋️ At the gym? Log it ✓"
        case ask
        /// Logs it when I leave after a real stay, with Undo.
        case auto
    }

    var id: String = UUID().uuidString
    var name: String
    var emoji: String = "📍"
    var place: Place
    /// The habit a stay here logs.
    var habitId: String?
    /// "What to buy here": shopping entries for this store ("Target").
    var store: String?
    var mode: Mode = .ask
    /// How long a stay has to be before its habit counts (nil: 20 min).
    var stayMinutes: Int?

    /// How long counts as "went", for its habit.
    var habitStay: TimeInterval { stayMinutes.map { TimeInterval($0 * 60) } ?? Visits.habitStay }

    /// Stay at least 10, 20 or 45 min (35.6).
    static let stayChoices = [10, 20, 45]

    /// iOS lets an app watch at most 20 places.
    static let limit = 20
}

/// My places, saved on the phone (UserDefaults, JSON).
enum MyPlaces {
    static let storageKey = "myPlaces"

    static func load(_ defaults: UserDefaults = .standard) -> [MyPlace] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([MyPlace].self, from: data)) ?? []
    }

    static func save(_ places: [MyPlace], _ defaults: UserDefaults = .standard) {
        let kept = Array(places.prefix(MyPlace.limit))
        defaults.set(try? JSONEncoder().encode(kept), forKey: storageKey)
    }

    /// "✅ Log it when I'm here" on a habit (35.6). On: its place logs it after a stay
    /// (one I already tagged there, or a new one). Off: the place forgets the habit, and
    /// goes if it was only for that. Pure: unit-tested.
    static func logging(habitId: String, emoji: String, at spot: Place?, on: Bool, stayMinutes: Int,
                        in places: [MyPlace]) -> [MyPlace] {
        var places = places
        let linked = places.firstIndex { $0.habitId == habitId }
        guard on, let spot else {
            if let linked {
                if places[linked].store == nil {
                    places.remove(at: linked)
                } else {
                    places[linked].habitId = nil
                    places[linked].mode = .ask
                }
            }
            return places
        }
        // Moved somewhere else: the old spot forgets it.
        if let linked, !Visits.isNear(places[linked].place, spot) {
            return logging(habitId: habitId, emoji: emoji, at: spot, on: on, stayMinutes: stayMinutes,
                           in: logging(habitId: habitId, emoji: emoji, at: nil, on: false, stayMinutes: stayMinutes, in: places))
        }
        let index = linked ?? places.firstIndex { $0.habitId == nil && Visits.isNear($0.place, spot) }
        if let index {
            places[index].habitId = habitId
            places[index].mode = .auto
            places[index].stayMinutes = stayMinutes
        } else {
            places.append(MyPlace(name: spot.name, emoji: emoji, place: spot, habitId: habitId, mode: .auto,
                                  stayMinutes: stayMinutes))
        }
        return places
    }

    /// A place already tagged at this spot (within about 150 m) or with this name.
    static func tagged(near place: Place?, named name: String, in places: [MyPlace]) -> MyPlace? {
        var probe = Item(title: "")
        probe.place = place
        probe.location = name
        return places.first { Visits.isAt($0, item: probe) }
    }
}
