import Foundation

/// A real place picked from search: "Blue Harbor" at "123 Main St, Riverton".
/// Items and list entries keep one next to their plain-text location.
struct Place: Codable, Equatable {
    var name: String
    /// "123 Main St, Riverton"; empty when search didn't give one.
    var address: String
    var latitude: Double
    var longitude: Double
    /// What Apple Maps calls it ("café", "bar", "restaurant"), so suggestions can fit
    /// the time of day. Nil: never looked up; "": looked, Maps doesn't say.
    var category: String? = nil

    /// How it reads in an item's "Where": "Blue Harbor, 123 Main St, Riverton".
    var label: String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty { return name }
        // An address search: the name is the street itself.
        if name.isEmpty || address.localizedCaseInsensitiveContains(name) { return address }
        return "\(name), \(address)"
    }

    /// Apple Maps right on the spot, with its name.
    var mapsURL: URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: name.isEmpty ? label : name),
            URLQueryItem(name: "ll", value: String(format: "%.6f,%.6f", latitude, longitude)),
        ]
        return components?.url
    }

    /// Google Maps on the same place (the app if it's installed, otherwise the web).
    var googleMapsURL: URL? {
        DetailLinks.googleMapsURL(for: address.isEmpty ? String(format: "%.6f,%.6f", latitude, longitude) : label)
    }

    /// "123 Main St, Riverton" from the bits search returns (any can be missing).
    static func address(number: String?, street: String?, city: String?) -> String {
        let line = [number, street].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return [line, city?.trimmingCharacters(in: .whitespaces) ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Which app opens a place (Settings → Location).
enum MapsApp: String, CaseIterable, Identifiable {
    case apple, google, ask

    static let storageKey = "mapsApp"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: return "Apple Maps"
        case .google: return "Google Maps"
        case .ask: return "Ask each time"
        }
    }
}

/// How much wait. uses location (Settings → Location). Each level adds to the one before.
enum LocationLevel: String, CaseIterable, Identifiable {
    /// No location at all; places are typed by hand.
    case off
    /// Search for real places when adding where something is.
    case search
    /// Also notices when I'm at places I tagged (coming next).
    case myPlaces

    static let storageKey = "locationLevel"

    static var current: LocationLevel {
        UserDefaults.standard.string(forKey: storageKey).flatMap(LocationLevel.init) ?? .search
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .search: return "Search places"
        case .myPlaces: return "My places"
        }
    }

    var detail: String {
        switch self {
        case .off: return "No location. Type addresses yourself."
        case .search: return "Find restaurants and addresses as you type, with directions in one tap."
        case .myPlaces: return "Also notices when you're at places you tag, like the gym or your Target. Nowhere else."
        }
    }
}
