import Foundation
import GRDB

/// A list I keep: groceries, restaurants to try, packing, gift ideas…
/// Lists hold things that aren't on the schedule. See docs/PRD.md.
struct ItemList: Identifiable, Equatable, Codable {
    enum Kind: String, Codable, CaseIterable {
        /// Things to buy; entries can say where (Target).
        case shopping
        /// Restaurants, bars, places to go.
        case places
        /// Things to bring.
        case packing
        /// Gift ideas, movies, books, anything I collect.
        case ideas
        case general
    }

    /// What happens when something is done (48.2). Gone when done: check it, it clears.
    /// Keep when done: want to → done, and it stays (movies, places, recipes).
    enum Style: String, Codable, CaseIterable {
        case gone
        case keep
    }

    var id: String = UUID().uuidString
    var name: String
    var kind: Kind = .general
    /// SF Symbol; nil = the kind's default.
    var icon: String?
    /// Shopping lists: the stores I get these things at ("Fresh-Mart", "Costco"). At any of
    /// them that's also in My places, the whole list comes up. Nil = none picked.
    var stores: [String]?
    /// Gone or keep when done. Nil = a list from before types (48.16): it acts as its
    /// kind's type and asks once "Looks good / Change type".
    var style: Style?
    /// Pinned to the top of Lists (48.1). Mine alone: never shared.
    var pinnedAt: Date?
    /// What its things can have (48.3). Nil = what its kind always had.
    var addOns: ListAddOns?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var symbol: String { icon ?? kind.defaultIcon }

    /// The type it acts as: the one picked, or its kind's.
    var type: Style { style ?? kind.defaultStyle }
    var keepsDone: Bool { type == .keep }
    /// Moved over from before types and not looked at yet.
    var needsTypeCheck: Bool { style == nil }
}

extension ItemList.Kind {
    var defaultIcon: String {
        switch self {
        case .shopping: return "cart"
        case .places: return "fork.knife"
        case .packing: return "suitcase"
        case .ideas: return "lightbulb"
        case .general: return "list.bullet"
        }
    }

    /// Places and ideas were kept already; groceries, packing and the rest clear.
    var defaultStyle: ItemList.Style {
        switch self {
        case .places, .ideas: return .keep
        case .shopping, .packing, .general: return .gone
        }
    }
}

extension ItemList.Style {
    var emoji: String { self == .keep ? "📒" : "✅" }
    var title: String { self == .keep ? "Keep when done" : "Gone when done" }
    var blurb: String {
        self == .keep ? "Want to → done, it stays. Movies, places, recipes."
            : "Check it, it clears. Groceries, packing, chores."
    }
}

/// One thing on a list. Checking it off keeps it (greyed) until I clear it.
struct ListEntry: Identifiable, Equatable, Codable {
    var id: String = UUID().uuidString
    var listId: String
    var text: String
    /// Where to get it ("Target"), for shopping lists.
    var store: String?
    var note: String?
    /// Where it is, for places lists ("Restaurants to try"), when picked from search.
    var place: Place?
    var isDone: Bool = false
    var doneAt: Date?
    /// Places: I went and loved it ("♥ Loved it"). Counts as been, and wait. leans on it.
    var lovedAt: Date?
    /// Each person's ratings (48.5): person (account id, or "me" signed out) → rating id → value.
    var ratings: [String: [String: Int]]?
    /// When it was last rated, for the wrap.
    var ratedAt: Date?
    var tags: [String]?
    var link: String?
    var quantity: Int?
    /// For / with who: "Maya", "Siblings".
    var forWho: String?
    /// Done together, on a shared list (48.6).
    var together: Bool?
    /// On a shared list (48.4): who added it and who checked it off ("Angel got this").
    var addedBy: String?
    var doneBy: String?
    /// It's for someone on the list (a gift): they never get it (backend/src/shares.ts).
    var forAccount: String?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
}

// Like items, the sync flag lives in a `needsSync` column only.
extension ItemList: FetchableRecord, PersistableRecord {
    static let databaseTableName = "itemList"
}

extension ListEntry: FetchableRecord, PersistableRecord {
    static let databaseTableName = "listEntry"
}
