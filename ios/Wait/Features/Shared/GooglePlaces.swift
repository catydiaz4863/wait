import CoreLocation
import Foundation

/// Place search from Google, through the backend (the key stays on the server; see
/// backend/src/places.ts). Nil means "not now": no backend, no key set, today's cap
/// used up, or Google is down. The search screen then uses Apple Maps instead.
@MainActor
enum GooglePlaces {
    struct Suggestion: Decodable, Equatable {
        let id: String
        let name: String
        let address: String
        let meters: Double?
    }

    /// After Google says no (no key, the cap), stop asking for a while.
    private static var offUntil: Date?

    static func search(_ query: String, near here: CLLocation?, session: String) async -> [Suggestion]? {
        var body: [String: Any] = ["query": query, "session": session]
        if let here {
            // Only a rough area (about 1 km), enough for "near me first". Not saved.
            body["lat"] = (here.coordinate.latitude * 100).rounded() / 100
            body["lon"] = (here.coordinate.longitude * 100).rounded() / 100
        }
        struct Answer: Decodable { let results: [Suggestion] }
        return await post("v1/places/search", body, as: Answer.self)?.results
    }

    /// The full place behind a suggestion; ends the search session (that's what keeps it free).
    static func place(for suggestion: Suggestion, session: String) async -> Place? {
        struct Found: Decodable { let name: String; let address: String; let latitude: Double; let longitude: Double }
        struct Answer: Decodable { let place: Found }
        guard let found = await post("v1/places/details",
                                     ["id": suggestion.id, "session": session, "name": suggestion.name],
                                     as: Answer.self)?.place else { return nil }
        return Place(name: found.name, address: found.address, latitude: found.latitude, longitude: found.longitude)
    }

    private static func post<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type) async -> T? {
        if let offUntil, offUntil > Date() { return nil }
        guard let config = SyncService.shared.config,
              let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        guard let result = try? await URLSession.shared.upload(for: request, from: data) else { return nil }
        let (reply, response) = result
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            // Out for today, not set up, or the server is having trouble: Apple for a
            // while instead of a failed call on every search (a fresh launch tries again).
            switch code {
            case 429: offUntil = Date().addingTimeInterval(3 * 3600)
            case 503: offUntil = Date().addingTimeInterval(15 * 60)
            case 400, 404: break  // just this search
            default: offUntil = Date().addingTimeInterval(5 * 60)
            }
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: reply)
    }
}

/// "0.8 mi" / "1.3 km": how far a place is, the way this phone measures.
enum Distance {
    static func text(meters: Double, miles: Bool = Locale.current.measurementSystem == .us) -> String {
        if miles {
            let value = meters / 1609.344
            return value < 10 ? String(format: "%.1f mi", value) : "\(Int(value.rounded())) mi"
        }
        if meters < 1000 { return "\(Int((meters / 10).rounded()) * 10) m" }
        let value = meters / 1000
        return value < 10 ? String(format: "%.1f km", value) : "\(Int(value.rounded())) km"
    }
}
