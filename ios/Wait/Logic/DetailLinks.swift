import Foundation

/// Something in an item I can tap: call, email, open a link, or find the place in Maps.
struct DetailLink: Identifiable, Equatable {
    enum Kind { case place, phone, email, link }

    var kind: Kind
    /// What I see: the number, address or link as written.
    var text: String
    /// Apple Maps for places.
    var url: URL
    /// Places only: the same place in Google Maps.
    var googleURL: URL?

    var id: String { url.absoluteString }

    var systemImage: String {
        switch kind {
        case .place: return "mappin.and.ellipse"
        case .phone: return "phone"
        case .email: return "envelope"
        case .link: return "link"
        }
    }
}

/// Finds the tappable bits in an item's location and note. Pure, unit-tested.
enum DetailLinks {
    /// With a `place` picked from search, Maps opens right on it.
    static func find(location: String?, note: String?, place: Place? = nil) -> [DetailLink] {
        var links: [DetailLink] = []
        if let spot = place, let url = spot.mapsURL {
            links.append(DetailLink(kind: .place, text: spot.label, url: url, googleURL: spot.googleMapsURL))
        } else if let place = location?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty,
           let url = mapsURL(for: place) {
            links.append(DetailLink(kind: .place, text: place, url: url, googleURL: googleMapsURL(for: place)))
        }
        guard let note, !note.isEmpty,
              let detector = try? NSDataDetector(
                  types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue
                      | NSTextCheckingResult.CheckingType.link.rawValue)
        else { return links }

        for match in detector.matches(in: note, range: NSRange(note.startIndex..., in: note)) {
            guard let range = Range(match.range, in: note) else { continue }
            let text = String(note[range])
            if let number = match.phoneNumber, let url = phoneURL(for: number) {
                links.append(DetailLink(kind: .phone, text: text, url: url))
            } else if let url = match.url {
                let isEmail = url.scheme == "mailto"
                links.append(DetailLink(
                    kind: isEmail ? .email : .link,
                    text: isEmail ? String(url.absoluteString.dropFirst("mailto:".count)) : text,
                    url: url))
            }
        }
        var seen = Set<String>()
        return links.filter { seen.insert($0.id).inserted }
    }

    static func mapsURL(for place: String) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "q", value: place)]
        return components?.url
    }

    static func googleMapsURL(for place: String) -> URL? {
        var components = URLComponents(string: "https://www.google.com/maps/search/")
        components?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: place)]
        return components?.url
    }

    static func phoneURL(for number: String) -> URL? {
        let dialable = number.filter { $0.isNumber || $0 == "+" }
        return dialable.count >= 3 ? URL(string: "tel:\(dialable)") : nil
    }
}
