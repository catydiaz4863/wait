import CoreLocation
import Foundation

/// New places near me from Apple Maps (free; no ratings, so each one links to Google
/// Maps for reviews). Where I am stays on the phone: the AI only picks what to search
/// for ("seafood restaurant"), the phone searches around me and drops places already
/// on my lists. Pure helpers here; the search itself is PlaceSearch.nearby.
enum Discover {
    /// What the chat asked the phone to look for, and the plan it's for (if any).
    struct Request: Equatable {
        var query: String
        var reason: String
        var itemId: String?
    }

    /// One new place, and how far it is.
    struct Found: Identifiable, Equatable {
        var place: Place
        var meters: CLLocationDistance
        var id: String { "\(place.name)|\(place.latitude)|\(place.longitude)" }
    }

    /// Searching this far around me.
    static let radius: CLLocationDistance = 12_000
    static let maxResults = 6

    /// The new ones, nearest first: not on any of my lists, not too far, no repeats.
    static func pick(_ places: [Place], around here: CLLocation, known: [ListEntry],
                     limit: Int = maxResults) -> [Found] {
        var seen = Set<String>()
        var out: [Found] = []
        for place in places {
            let meters = here.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
            let key = normalized(place.name)
            guard meters <= radius * 2, !key.isEmpty, !seen.contains(key), !isKnown(place, known: known) else { continue }
            seen.insert(key)
            out.append(Found(place: place, meters: meters))
        }
        return Array(out.sorted { $0.meters < $1.meters }.prefix(limit))
    }

    /// Already on one of my lists (to try, been, loved): same name, or the same spot.
    static func isKnown(_ place: Place, known: [ListEntry]) -> Bool {
        let name = normalized(place.name)
        let here = CLLocation(latitude: place.latitude, longitude: place.longitude)
        return known.contains { entry in
            if let spot = entry.place,
               here.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude)) < 40,
               normalized(spot.name) == name { return true }
            let text = normalized(entry.text)
            return !text.isEmpty && (text == name || (text.count >= 5 && name.hasPrefix(text)))
        }
    }

    /// "Renée's Café" → "marlowes cafe": for comparing names.
    static func normalized(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").joined(separator: " ")
    }

    /// "0.4 mi", "3 km" in my units.
    static func distance(_ meters: CLLocationDistance) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    /// Where "Save to try" goes: a to-try places list, else any places list. Nil: make
    /// "Restaurants to try" (or "Places to go" for a park, museum…).
    static func saveList(for place: Place, lists: [ItemList]) -> ItemList? {
        let places = lists.filter { $0.kind == .places && $0.deletedAt == nil }
        return places.first { $0.name.localizedCaseInsensitiveContains("try") } ?? places.first
    }

    static func newListName(for place: Place) -> String {
        let kind = place.category ?? ""
        return kind.isEmpty || PlaceKind.eatAndDrink.contains(kind) ? "Restaurants to try" : "Places to go"
    }

    /// Quick searches for the Discover sheet: what fits now, then things I love
    /// ("Loves seafood" → "Seafood").
    static func ideas(memories: [Memory], now: Date, calendar: Calendar = .current) -> [String] {
        let hour = calendar.component(.hour, from: now)
        var ideas: [String]
        switch hour {
        case 5..<11: ideas = ["Brunch", "Coffee", "Bakery"]
        case 11..<15: ideas = ["Lunch", "Coffee", "Tacos"]
        case 15..<18: ideas = ["Coffee", "Dessert", "Happy hour"]
        case 18..<21: ideas = ["Dinner", "Dessert", "Cocktail bar"]
        default: ideas = ["Bar", "Late night food", "Dessert"]
        }
        for memory in memories where memory.category == .likes {
            let text = memory.text.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["Loves ", "Likes ", "Really likes "] where text.hasPrefix(prefix) {
                let thing = String(text.dropFirst(prefix.count))
                let words = thing.split(separator: " ")
                if (1...3).contains(words.count), !thing.contains("'"), !words.contains("at") {
                    let idea = thing.prefix(1).uppercased() + thing.dropFirst()
                    if !ideas.contains(where: { $0.caseInsensitiveCompare(idea) == .orderedSame }) { ideas.insert(idea, at: 0) }
                }
            }
        }
        return Array(ideas.prefix(6))
    }
}
