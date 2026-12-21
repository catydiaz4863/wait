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

    /// What a list is for (50): I pick it, the app never guesses. It decides what happens
    /// when something's done and which add-ons are offered (you can't "get" a movie).
    enum Purpose: String, Codable, CaseIterable, Identifiable {
        /// Buy or bring: groceries, gifts, packing. Checked things go away.
        case get
        /// Chores, errands. Checked things go away.
        case todo
        /// Places, movies, books, ideas. Done stays.
        case keep
        var id: String { rawValue }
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
    /// What it's for (50). Nil = not picked yet: it works the way it always did, and asks
    /// in one small line. Kept in step with `style` so older apps keep working.
    var purpose: Purpose?
    /// Who picked it last and when, so the others on a shared list see "Angel set this to 🛒".
    var purposeBy: String?
    var purposeAt: Date?
    /// Pinned to the top of Lists (48.1). Mine alone: never shared.
    var pinnedAt: Date?
    /// What its things can have (48.3). Nil = what its kind always had.
    var addOns: ListAddOns?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var symbol: String { icon ?? kind.defaultIcon }

    /// The type it acts as: the one picked, or its kind's.
    var type: Style { purpose?.style ?? style ?? kind.defaultStyle }
    var keepsDone: Bool { type == .keep }
    /// From before purposes (50.4): asks "What's this list for?" in one small line.
    var needsPurpose: Bool { purpose == nil }
    /// 🛒 ✅ 📒 once picked; before that, the old ✅ / 📒.
    var badge: String { purpose?.emoji ?? type.emoji }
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

extension ItemList.Purpose {
    var emoji: String {
        switch self {
        case .get: return "🛒"
        case .todo: return "✅"
        case .keep: return "📒"
        }
    }

    var title: String {
        switch self {
        case .get: return "To get"
        case .todo: return "To do"
        case .keep: return "To try & keep"
        }
    }

    var blurb: String {
        switch self {
        case .get: return "Buy or bring. Checked things go away."
        case .todo: return "Chores, errands. Checked things go away."
        case .keep: return "Places, movies, books, ideas. Done stays."
        }
    }

    var style: ItemList.Style { self == .keep ? .keep : .gone }

    /// The add-ons that make sense for it (50.0).
    var offers: [ListAddOns.AddOn] {
        switch self {
        case .get: return [.quantity, .claims, .place, .link, .tags, .forWho]
        case .todo: return [.plan, .place, .link, .tags, .forWho]
        case .keep: return [.ratings, .link, .place, .tags, .plan, .forWho]
        }
    }

    /// A new blank list's kind, for its placeholder ("Add something to get…") and stores.
    var blankKind: ItemList.Kind {
        switch self {
        case .get: return .shopping
        case .todo: return .general
        case .keep: return .ideas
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
