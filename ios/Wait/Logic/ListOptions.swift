import Foundation

/// 🎛 View & filter (66): the sheet behind the sliders in a list's search bar, the thin row
/// of chips under search while something is on, and what grid cards show.
enum ListOptions {
    /// What a grid card shows, remembered for each list on this phone. All on to start.
    enum CardPart: String, CaseIterable, Identifiable {
        /// The picture across the top, when it has one.
        case picture
        /// With no picture: a peek at the recipe, or the note.
        case preview
        /// The quiet line: time, ingredients, link, times made.
        case details

        var id: String { rawValue }

        var label: String {
            switch self {
            case .picture: return "Picture"
            case .preview: return "Preview"
            case .details: return "Details"
            }
        }
    }

    private static func key(_ listId: String) -> String { "listCardHide.\(listId)" }

    static func hiddenParts(_ listId: String, defaults: UserDefaults = .standard) -> Set<CardPart> {
        Set((defaults.stringArray(forKey: key(listId)) ?? []).compactMap(CardPart.init(rawValue:)))
    }

    static func setHiddenParts(_ listId: String, _ parts: Set<CardPart>, defaults: UserDefaults = .standard) {
        if parts.isEmpty {
            defaults.removeObject(forKey: key(listId))
        } else {
            defaults.set(parts.map(\.rawValue).sorted(), forKey: key(listId))
        }
    }

    /// Rows or Grid: every list but a diary, which has its grid only with pictures on.
    static func offersGrid(_ list: ItemList) -> Bool {
        !list.isDiary || list.features.photos
    }

    /// A card with no picture shows a peek instead: the recipe's first steps, else its
    /// ingredients, else its note.
    static func preview(_ entry: ListEntry) -> String? {
        func clean(_ lines: [String]?) -> [String] {
            (lines ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let steps = clean(entry.steps)
        if !steps.isEmpty { return steps.prefix(3).joined(separator: " ") }
        let ingredients = clean(entry.ingredients)
        if !ingredients.isEmpty { return ingredients.joined(separator: ", ") }
        let note = entry.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return note.isEmpty ? nil : note
    }

    /// The sorts a list offers: always Usual and Newest; Top rated with star ratings,
    /// Most votes with 👍, Most made / Most been where +1 counts.
    static func orders(_ list: ItemList) -> [ListItems.Order] {
        let features = list.features
        var out: [ListItems.Order] = [.usual]
        if features.ratings.contains(where: { $0.style != .votes }) { out.append(.topRated) }
        if features.hasVotes { out.append(.mostVotes) }
        if againLine(list) != nil { out.append(.mostDone) }
        out.append(.newest)
        return out
    }

    static func label(_ order: ListItems.Order, list: ItemList) -> String {
        switch order {
        case .usual: return "Usual"
        case .topRated: return "⭐ Top rated"
        case .mostVotes: return "👍 Most votes"
        case .mostDone: return "Most \((againLine(list) ?? "done").lowercased())"
        case .newest: return "Newest"
        }
    }

    /// "Made" on recipes, "Been" on places: the lists where +1 counts (55.8).
    private static func againLine(_ list: ItemList) -> String? {
        guard list.features.liveStages != nil else { return nil }
        if list.features.recipe { return "Made" }
        if list.kind == .places || list.features.place { return "Been" }
        return nil
    }

    /// One chip under search for each thing that's on, in the sheet's order.
    struct Active: Equatable, Identifiable {
        enum Kind: Equatable {
            case order
            case tag(String)
            case value(field: String, value: String)
        }
        let kind: Kind
        let label: String
        var id: String {
            switch kind {
            case .order: return "order"
            case .tag(let tag): return "tag.\(tag)"
            case .value(let field, let value): return "value.\(field).\(value)"
            }
        }
    }

    static func active(_ list: ItemList, order: ListItems.Order, tags: Set<String>,
                       values: [String: Set<String>]) -> [Active] {
        var out: [Active] = []
        if order != .usual { out.append(Active(kind: .order, label: label(order, list: list))) }
        for field in list.features.filterFields {
            for value in (values[field.id] ?? []).sorted() {
                let text = field.kind == .yesNo ? (field.display(value) ?? field.name) : value
                out.append(Active(kind: .value(field: field.id, value: value), label: text))
            }
        }
        for tag in tags.sorted() {
            out.append(Active(kind: .tag(tag), label: "🏷 \(tag)"))
        }
        return out
    }
}
