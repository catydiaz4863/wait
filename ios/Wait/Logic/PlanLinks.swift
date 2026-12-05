import Foundation

/// Where my lists meet my plans. Pure logic, unit-tested.
///
/// - Errands: a plan or to-do that mentions a store ("Target run", 📍 Target) brings
///   the things I need from there ("conditioner, eggs"). "Groceries" brings my grocery list.
/// - Packing: a trip brings my packing list, with a nudge the evening before.
/// - After: a plan at a place from a to-try list asks "How was it?" and can add it to Favorites.
enum PlanLinks {
    struct Errands: Identifiable, Equatable {
        let list: ItemList
        let entries: [ListEntry]

        var id: String { list.id }
    }

    // MARK: - Errands

    /// The open entries I could take care of during this plan, grouped by list.
    static func errands(for item: Item, lists: [ItemList], entries: [ListEntry]) -> [Errands] {
        guard item.kind == .plan || item.kind == .task else { return [] }
        let text = [item.title, item.location ?? ""].joined(separator: " ")
        var out: [Errands] = []
        for list in lists where list.deletedAt == nil {
            let open = entries.filter { $0.listId == list.id && !$0.isDone && $0.deletedAt == nil }
            guard !open.isEmpty else { continue }
            let wholeList = list.kind == .shopping && mentionsList(list, in: text)
            let matching = open.filter { entry in
                if let store = entry.store, !store.isEmpty {
                    return mentions(store, in: text)  // "from Target" only counts at Target
                }
                return wholeList
            }
            if !matching.isEmpty { out.append(Errands(list: list, entries: matching)) }
        }
        return out
    }

    /// "Groceries" matches "groceries run", "grocery store", "supermarket"; other lists by name.
    static func mentionsList(_ list: ItemList, in text: String) -> Bool {
        let name = list.name.lowercased()
        if mentions(name, in: text) { return true }
        if name.hasSuffix("s"), mentions(String(name.dropLast()), in: text) { return true }
        if name.contains("grocer") || name.contains("mandado") || name.contains("supermercado") {
            return ["grocery", "groceries", "supermarket", "supermercado", "mandado", "food shopping"]
                .contains { mentions($0, in: text) }
        }
        return false
    }

    /// Whole words, any case: "Target" in "Target run", not in "targeted".
    static func mentions(_ phrase: String, in text: String) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let trimmed = fold(phrase.trimmingCharacters(in: .whitespacesAndNewlines))
        guard trimmed.count >= 2 else { return false }
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: trimmed) + "(?![\\p{L}\\p{N}])"
        return fold(text).range(of: pattern, options: .regularExpression) != nil
    }

    /// "Conditioner, eggs +2"
    static func summary(_ entries: [ListEntry], shown: Int = 3) -> String {
        let names = entries.prefix(shown).map(\.text).joined(separator: ", ")
        return entries.count > shown ? "\(names) +\(entries.count - shown)" : names
    }

    // MARK: - Packing

    static func isTrip(_ item: Item) -> Bool {
        guard item.kind == .plan else { return false }
        if item.timePrecision == .range { return true }
        let words = ["trip", "flight", "vacation", "getaway", "weekend away", "camping", "festival",
                     "viaje", "vuelo", "vacaciones"]
        return words.contains { mentions($0, in: item.title) }
    }

    /// The packing list for a trip: one named after it ("Miami packing"), else my general one.
    static func packing(for item: Item, lists: [ItemList], entries: [ListEntry]) -> Errands? {
        guard isTrip(item) else { return nil }
        let packingLists = lists.filter { $0.kind == .packing && $0.deletedAt == nil }
        let named = packingLists.first { list in
            list.name.split(separator: " ").map(String.init)
                .filter { !["packing", "pack", "list", "for", "the"].contains($0.lowercased()) }
                .contains { mentions($0, in: item.title) || mentions($0, in: item.location ?? "") }
        }
        guard let list = named ?? packingLists.first else { return nil }
        let open = entries.filter { $0.listId == list.id && !$0.isDone && $0.deletedAt == nil }
        return open.isEmpty ? nil : Errands(list: list, entries: open)
    }

    /// The evening before the trip, at 7 PM (nil if that's already past).
    static func packingNudge(for item: Item, now: Date, calendar: Calendar) -> Date? {
        guard let start = item.startAt,
              let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: start)),
              let at = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: dayBefore),
              at > now else { return nil }
        return at
    }

    // MARK: - After

    struct Visit: Identifiable, Equatable {
        let plan: Item
        let entry: ListEntry
        let list: ItemList

        var id: String { plan.id + entry.id }
    }

    static let favoritesName = "Favorites"

    /// Plans done in the last 3 days at a place still on a to-try list: "How was it?"
    static func visits(items: [Item], lists: [ItemList], entries: [ListEntry], now: Date) -> [Visit] {
        let toTry = lists.filter {
            $0.kind == .places && $0.deletedAt == nil && $0.name.lowercased() != favoritesName.lowercased()
        }
        guard !toTry.isEmpty else { return [] }
        let since = now.addingTimeInterval(-3 * 24 * 60 * 60)
        var out: [Visit] = []
        for plan in items where plan.kind == .plan && plan.status == .done && plan.deletedAt == nil {
            guard let done = plan.completedAt, done > since, done <= now else { continue }
            let text = [plan.title, plan.location ?? ""].joined(separator: " ")
            for list in toTry {
                for entry in entries where entry.listId == list.id && !entry.isDone && entry.deletedAt == nil {
                    guard mentions(entry.text, in: text), !out.contains(where: { $0.entry.id == entry.id }) else { continue }
                    out.append(Visit(plan: plan, entry: entry, list: list))
                }
            }
        }
        return out
    }
}
