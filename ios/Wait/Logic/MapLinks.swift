import Foundation

/// Reads Apple Maps and Google Maps links ("Share" → "Copy link") into a place:
/// its name, where it is, or what to search for. Short links (maps.app.goo.gl,
/// maps.apple/p/…) are opened first to get the full link. Pure, unit-tested.
enum MapLinks {
    struct Found: Equatable {
        var name: String?
        var latitude: Double?
        var longitude: Double?
        /// An address or name to look up when there's no spot ("123 Main St, Austin").
        var query: String?

        var hasSpot: Bool { latitude != nil && longitude != nil }
    }

    /// The first maps link in pasted text (Google's share text has a name line before it).
    static func url(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).first { isMapLink($0) }
    }

    /// Every maps link in the text, with where it sits in it.
    static func links(in text: String) -> [(url: URL, range: Range<String.Index>)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let url = match.url, isMapLink(url), let range = Range(match.range, in: text) else { return nil }
            return (url, range)
        }
    }

    static func isMapLink(_ url: URL) -> Bool {
        isApple(url) || isGoogle(url) || needsOpening(url)
    }

    /// Short links that only say where they lead after opening them.
    static func needsOpening(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        return host == "maps.app.goo.gl" || (host == "goo.gl" && url.path().hasPrefix("/maps"))
            || host == "maps.apple" || (isApple(url) && url.path().hasPrefix("/p/"))
    }

    static func parse(_ url: URL) -> Found? {
        let found: Found
        if isApple(url) {
            found = apple(url)
        } else if isGoogle(url) {
            found = google(url)
        } else {
            return nil
        }
        return found.hasSpot || found.query != nil || found.name != nil ? found : nil
    }

    // MARK: Apple Maps

    private static func isApple(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        return host == "maps.apple.com" || host == "maps.apple"
    }

    /// ?ll=30.26,-97.74&q=Los+Mariscos · ?coordinate=…&name=… · ?address=… · ?daddr=…
    private static func apple(_ url: URL) -> Found {
        let items = queryItems(url)
        var found = Found()
        if let spot = coordinates(items["coordinate"] ?? items["ll"] ?? "") {
            (found.latitude, found.longitude) = spot
        }
        let q = items["q"]
        if let q, let spot = coordinates(q), !found.hasSpot {
            (found.latitude, found.longitude) = spot
        } else {
            found.name = nonEmpty(items["name"] ?? q)
        }
        found.query = nonEmpty(items["address"] ?? items["daddr"])
        if !found.hasSpot, found.query == nil { found.query = found.name }
        return found
    }

    // MARK: Google Maps

    private static func isGoogle(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        let isGoogleHost = host == "maps.google.com" || host.hasPrefix("www.google.") || host.hasPrefix("google.")
        return isGoogleHost && (host.hasPrefix("maps.") || url.path().hasPrefix("/maps"))
    }

    /// /maps/place/Los+Mariscos/@30.26,-97.74,17z/data=…!3d30.2672!4d-97.7431 · ?q=… · ?query=…
    private static func google(_ url: URL) -> Found {
        var found = Found()
        let text = url.absoluteString.removingPercentEncoding ?? url.absoluteString

        // The place itself (!3d lat !4d lon) beats the map's view (@lat,lon).
        if let lat = number(after: "!3d", in: text), let lon = number(after: "!4d", in: text) {
            (found.latitude, found.longitude) = (lat, lon)
        } else if let at = text.range(of: "/@"),
                  let spot = coordinates(String(text[at.upperBound...].prefix { $0 != "/" && $0 != "?" })) {
            (found.latitude, found.longitude) = spot
        }

        let parts = url.pathComponents
        if let index = parts.firstIndex(of: "place"), parts.indices.contains(index + 1) {
            let name = parts[index + 1].replacingOccurrences(of: "+", with: " ")
            found.name = nonEmpty(name.removingPercentEncoding ?? name)
        }

        let items = queryItems(url)
        if let q = items["q"] ?? items["query"] ?? items["destination"] ?? items["daddr"] {
            if let spot = coordinates(q) {
                if !found.hasSpot { (found.latitude, found.longitude) = spot }
            } else {
                found.query = nonEmpty(q)
            }
        }
        if !found.hasSpot, found.query == nil { found.query = found.name }
        return found
    }

    // MARK: Bits

    private static func queryItems(_ url: URL) -> [String: String] {
        var items: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            guard let value = item.value, items[item.name] == nil else { continue }
            items[item.name] = value.replacingOccurrences(of: "+", with: " ")
        }
        return items
    }

    /// "30.2672,-97.7431" (spaces and a zoom like ",17z" allowed after it).
    static func coordinates(_ text: String) -> (Double, Double)? {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return (lat, lon)
    }

    private static func number(after marker: String, in text: String) -> Double? {
        guard let range = text.range(of: marker, options: .backwards) else { return nil }
        let digits = text[range.upperBound...].prefix { $0.isNumber || $0 == "." || $0 == "-" }
        return Double(digits)
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
