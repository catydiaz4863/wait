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

    /// A place already tagged at this spot (within about 150 m) or with this name.
    static func tagged(near place: Place?, named name: String, in places: [MyPlace]) -> MyPlace? {
        var probe = Item(title: "")
        probe.place = place
        probe.location = name
        return places.first { Visits.isAt($0, item: probe) }
    }
}
