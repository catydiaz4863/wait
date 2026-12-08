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

    /// Stores and words that make a plan a shopping trip, so the "anywhere" things
    /// on my shopping lists come along. ("run" alone could be a jog, so it isn't here.)
    static let shoppingWords = [
        "target", "walmart", "costco", "trader joe's", "trader joes", "whole foods", "aldi", "kroger",
        "publix", "safeway", "wegmans", "shoprite", "stop & shop", "key food", "c-town", "food bazaar",
        "h-e-b", "heb", "cvs", "walgreens", "duane reade", "rite aid", "home depot", "ikea", "sephora",
        "ulta", "marshalls", "tj maxx", "dollar tree", "bodega", "supermarket", "supermercado",
        "grocery", "groceries", "shopping", "errands", "compras", "mandado", "store", "tienda", "pharmacy",
    ]

    /// The open entries I could take care of during this plan, grouped by list:
    /// things marked for a store it mentions, and on a shopping trip, the shopping-list
    /// things not marked for any store. Things marked for another store stay out.
    static func errands(for item: Item, lists: [ItemList], entries: [ListEntry]) -> [Errands] {
        guard item.kind == .plan || item.kind == .task else { return [] }
        let text = [item.title, item.location ?? ""].joined(separator: " ")
        let open = entries.filter { !$0.isDone && $0.deletedAt == nil }
        let storeNames = Set(open.compactMap { $0.store?.lowercased() }.filter { !$0.isEmpty })
        let shoppingTrip = shoppingWords.contains { mentions($0, in: text) }
            || storeNames.contains { mentions($0, in: text) }

        var out: [Errands] = []
        for list in lists where list.deletedAt == nil {
            let onList = open.filter { $0.listId == list.id }
            guard !onList.isEmpty else { continue }
            // A plan at one of the list's stores ("Costco run"): the whole list, anything goes.
            if (list.stores ?? []).contains(where: { mentions($0.lowercased(), in: text) }) {
                out.append(Errands(list: list, entries: onList))
                continue
            }
            let wholeList = list.kind == .shopping && (shoppingTrip || mentionsList(list, in: text))
            let matching = onList.filter { entry in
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
        let fold: (String) -> String = {
            $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .replacingOccurrences(of: "’", with: "'")  // the iPhone keyboard's curly apostrophe
                .replacingOccurrences(of: "‘", with: "'")
        }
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

    /// "🛒 While you're there: conditioner, eggs" and "🧳 Pack: 5 things on Packing", for rows.
    static func lines(for item: Item, lists: [ItemList], entries: [ListEntry]) -> [String] {
        guard item.status == .open || item.status == .waiting else { return [] }
        var out = errands(for: item, lists: lists, entries: entries).map { errands in
            "🛒 While you're there: " + summary(errands.entries)
        }
        if let packing = packing(for: item, lists: lists, entries: entries) {
            let count = packing.entries.count
            out.append("🧳 Pack: \(count == 1 ? "1 thing" : "\(count) things") on \(packing.list.name)")
        }
        return out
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

    /// Plans that happened in the last 3 days (marked done, or their time passed) at a place
    /// still on a to-try list: "How was it?"
    static func visits(
        items: [Item], lists: [ItemList], entries: [ListEntry], now: Date, calendar: Calendar = .current
    ) -> [Visit] {
        let toTry = lists.filter {
            $0.kind == .places && $0.deletedAt == nil && $0.name.lowercased() != favoritesName.lowercased()
        }
        guard !toTry.isEmpty else { return [] }
        let since = now.addingTimeInterval(-3 * 24 * 60 * 60)
        var out: [Visit] = []
        for plan in items where plan.kind == .plan && plan.deletedAt == nil {
            guard let happened = happenedAt(plan, calendar: calendar), happened > since, happened <= now else { continue }
            for list in toTry {
                for entry in entries where entry.listId == list.id && !entry.isDone && entry.deletedAt == nil {
                    guard isAt(entry.text, plan), !out.contains(where: { $0.entry.id == entry.id }) else { continue }
                    out.append(Visit(plan: plan, entry: entry, list: list))
                }
            }
        }
        return out
    }

    /// When a plan was over: when I marked it done, or when its time ended.
    static func happenedAt(_ plan: Item, calendar: Calendar) -> Date? {
        switch plan.status {
        case .done: return plan.completedAt
        case .dropped: return nil
        case .open, .waiting: break
        }
        guard let start = plan.startAt else { return nil }
        let day = calendar.startOfDay(for: start)
        switch plan.timePrecision {
        case .exact:
            return plan.endAt ?? start.addingTimeInterval(60 * 60)
        case .partOfDay:
            return day.addingTimeInterval(TimeInterval(Slotting.window(for: plan.partOfDay).end * 60))
        case .day:
            return calendar.date(byAdding: .day, value: 1, to: day)
        case .range:
            return plan.endAt.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        case .none:
            return nil
        }
    }

    /// The plan is at this place: its name is in the title or location ("Dinner at Marlowe's"),
    /// or the location's name is in the entry ("Blue Harbor" for "Blue Harbor, Chelsea Market").
    static func isAt(_ place: String, _ plan: Item) -> Bool {
        if mentions(place, in: [plan.title, plan.location ?? ""].joined(separator: " ")) { return true }
        guard let name = plan.location?.split(separator: ",").first?
            .trimmingCharacters(in: .whitespacesAndNewlines), name.count >= 3 else { return false }
        return mentions(name, in: place)
    }
}
