import MapKit

/// What kind of place Apple Maps says it is, in plain words ("café", "bar"), so wait.
/// can suggest brunch spots in the morning and bars late at night.
enum PlaceKind {
    static func name(for category: MKPointOfInterestCategory?) -> String {
        guard let category else { return "" }
        switch category {
        case .restaurant: return "restaurant"
        case .cafe: return "café"
        case .bakery: return "bakery"
        case .nightlife: return "bar"
        case .brewery: return "brewery"
        case .winery: return "winery"
        case .distillery: return "distillery"
        case .foodMarket: return "food market"
        case .store: return "store"
        case .park, .nationalPark: return "park"
        case .beach: return "beach"
        case .museum: return "museum"
        case .theater: return "theater"
        case .movieTheater: return "movie theater"
        case .musicVenue: return "music venue"
        case .amusementPark: return "amusement park"
        case .zoo: return "zoo"
        case .aquarium: return "aquarium"
        case .stadium: return "stadium"
        case .fitnessCenter: return "gym"
        case .hotel: return "hotel"
        case .spa: return "spa"
        case .bowling: return "bowling"
        case .miniGolf, .golf: return "golf"
        default: return ""
        }
    }

    /// Food and drink: the places suggestions are about.
    static let eatAndDrink: Set<String> = ["restaurant", "café", "bakery", "bar", "brewery", "winery", "distillery", "food market"]
}
