import Foundation

/// Map links pasted into the chat: "dinner here friday 8pm https://maps.app.goo.gl/…".
/// Before sending, each link becomes the place's name and address, so the AI files it
/// like any place I typed; after, the exact place goes onto what it made.
extension CaptureMapper {
    /// The message with each maps link swapped for "(at Los Mariscos, 123 Main St)",
    /// and the places found. Links that can't be read stay as they are.
    @MainActor
    static func resolvingMapLinks(in text: String) async -> (text: String, places: [Place]) {
        let links = MapLinks.links(in: text)
        guard !links.isEmpty else { return (text, []) }
        var out = text
        var places: [Place] = []
        // From the end, so earlier ranges stay right.
        for link in links.reversed() {
            guard let place = await PlaceSearch.shared.place(fromLink: link.url) else { continue }
            places.insert(place, at: 0)
            out.replaceSubrange(link.range, with: "(at \(place.label))")
        }
        return (out, places)
    }

    /// Puts the linked places onto what the chat made: items and list entries that
    /// mention them, or, with one link and one new thing, that thing.
    static func attach(_ places: [Place], to result: inout CaptureResult) {
        guard !places.isEmpty else { return }

        for index in result.created.indices {
            let item = result.created[index]
            let match = places.first { mentions(item.location, $0) || mentions(item.title, $0, nameOnly: true) }
                ?? (places.count == 1 && result.created.count == 1 ? places[0] : nil)
            guard let match else { continue }
            result.created[index].place = match
            result.created[index].location = match.label
        }
        for index in result.changes.indices {
            let after = result.changes[index].after
            guard let match = places.first(where: { mentions(after.location, $0) }) else { continue }
            result.changes[index].after.place = match
            result.changes[index].after.location = match.label
        }
        let added = result.listChanges.indices.filter { result.listChanges[$0].kind == .added }
        for index in added {
            let entry = result.listChanges[index].after
            let match = places.first { mentions(entry.text, $0, nameOnly: true) }
                ?? (places.count == 1 && added.count == 1 && result.created.isEmpty ? places[0] : nil)
            if let match { result.listChanges[index].after.place = match }
        }
    }

    /// "Dinner at Los Mariscos" mentions Los Mariscos; "Los Mariscos, 123 Main St" too.
    static func mentions(_ text: String?, _ place: Place, nameOnly: Bool = false) -> Bool {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), text.count >= 3 else { return false }
        let name = place.name.trimmingCharacters(in: .whitespaces)
        if name.count >= 3, text.localizedCaseInsensitiveContains(name) { return true }
        return !nameOnly && place.label.localizedCaseInsensitiveContains(text)
    }
}
