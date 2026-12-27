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

    /// What a list was for in section 50 (🛒 ✅ 📒). Not used anymore (51: no types), but
    /// kept so lists from those builds still read and sync.
    enum Purpose: String, Codable, CaseIterable {
        case get, todo, keep
    }

    var id: String = UUID().uuidString
    var name: String
    var kind: Kind = .general
    /// What sits by its name (list icons): an SF Symbol name ("cart"), an emoji ("🍒"),
    /// `ItemList.noIcon` for none, or nil to let wait. pick from its name (or its kind).
    var icon: String?
    /// Shopping lists: the stores I get these things at ("Fresh-Mart", "Costco"). At any of
    /// them that's also in My places, the whole list comes up. Nil = none picked.
    var stores: [String]?
    /// 📒 Keep what's done (51): .keep stays under "Done", .gone folds away. Nil = a list
    /// from before, which acts the way its kind always did until it's moved over.
    var style: Style?
    /// Section 50 only (see Purpose). Read, never shown.
    var purpose: Purpose?
    var purposeBy: String?
    var purposeAt: Date?
    /// Pinned to the top of Lists (48.1). Mine alone: never shared.
    var pinnedAt: Date?
    /// What its things can have (48.3). Nil = what its kind always had.
    var addOns: ListAddOns?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    /// The SF Symbol wait. shows, for places that can only draw a symbol. Lists with an
    /// emoji or no icon get their guess there.
    var symbol: String {
        if case .symbol(let name) = look { return name }
        return guessedSymbol
    }

    /// What wait. picks when I haven't: a guess from the name, else the kind's.
    var guessedSymbol: String { ListIconGuess.symbol(for: name) ?? kind.defaultIcon }

    /// An icon, an emoji, or nothing at all: what the tile by its name shows.
    var look: Look {
        guard let icon = icon?.trimmingCharacters(in: .whitespaces), !icon.isEmpty else {
            return .symbol(guessedSymbol)
        }
        if icon == Self.noIcon { return .none }
        // SF Symbol names are plain lowercase letters and dots; anything else is an emoji.
        if icon.unicodeScalars.contains(where: { !$0.isASCII }) { return .emoji(icon) }
        return .symbol(icon)
    }

    enum Look: Equatable {
        case symbol(String)
        case emoji(String)
        case none
    }

    /// Stored in `icon` for "no icon, just the name".
    static let noIcon = "none"

    /// Keep or gone: the switch, or what it did before (section 50, or its kind).
    var type: Style { style ?? purpose.map { $0 == .keep ? .keep : .gone } ?? kind.defaultStyle }
    var keepsDone: Bool { type == .keep }
    /// 📍 Pops up at stores (51.6): on when it has a stores list, even an empty one.
    /// Stores are mine alone, so on a friend's grocery list I always get to pick mine.
    func popsUpAtStores(mine: Bool) -> Bool { stores != nil || (!mine && kind == .shopping) }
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
    /// Where it is, picked on the map (🔎 Map). Optional: `location` is enough.
    var place: Place?
    /// Where it is in my own words (51.4): "the truck behind Shell on 10th". With a map
    /// place, nil (the place's name and address say it).
    var location: String?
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
    /// Your own fields' values (53): field id → what was typed or picked.
    var fieldValues: [String: String]?
    /// Its stage (55): a ListStage id from its list.
    var stage: String?
    /// 💲 Price (59), in cents, as typed. Nil: none.
    var price: Int?
    /// ✨ A guess for it (59.5), in cents: shown gray with a ~ until a real price replaces it.
    var priceGuess: Int?
    /// 🍳 Recipe (59.3): one per line, in order.
    var ingredients: [String]?
    var steps: [String]?
    /// ⏱ How long it takes, in minutes, and 🍽 how many it serves.
    var minutes: Int?
    var serves: Int?
    /// 🖼 Its picture (64): the name of a photo file saved on this phone (ListPhotos).
    /// Only the name syncs, never the photo: elsewhere it shows "on Ale's phone".
    var photo: String?
    /// "+1 Cooked it" (55.8): how many times it's been done, and the last time. Its stage
    /// stays: a recipe made 3 times is still a Go-to.
    var timesDone: Int?
    var lastDoneAt: Date?
    /// 📸 Its day on a diary list (65): "2026-12-24", local. Today unless changed;
    /// nil = the day it was added (see Diary.day).
    var day: String?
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
