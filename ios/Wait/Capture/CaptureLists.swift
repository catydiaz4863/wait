import Foundation

/// The list side of a capture: what my lists look like to Claude, what it wants
/// done to them, and turning that into changes. Pure, unit-tested.

/// One of my lists as Claude sees it: name, kind and what's still on it.
/// Checked-off things stay on the phone, except places I went to (my taste).
/// Notes only for places.
struct ExistingList: Encodable, Equatable {
    struct Entry: Encodable, Equatable {
        var ref: String
        var text: String
        var store: String
        /// Only for place lists ("brunch, Maya recommended"), so suggestions can use it.
        var note: String = ""
        /// Places: "café", "bar"… (from Apple Maps), whether I've been, and loved it.
        var type: String = ""
        var been: Bool = false
        var loved: Bool = false
        /// What its add-ons hold now (60): "for Maya · $24 · Idea".
        var details: String = ""
    }

    var ref: String
    var name: String
    var kind: String
    /// The add-ons it has on (60): "price", "stages: Idea, Bought, Given", "Format (one of: Kindle, Hardcover)".
    var fields: [String] = []
    var entries: [Entry]
}

/// My lists with short refs ("l2" for a list, "e7" for an entry).
struct ListContext {
    var lists: [String: ItemList] = [:]
    var entries: [String: ListEntry] = [:]
    var wire: [ExistingList] = []

    static let maxLists = 40
    static let maxEntries = 250
    /// Places I've been to, per list (loved ones first, then the latest).
    static let maxBeenPerList = 30

    static func build(lists: [ItemList], entries: [ListEntry]) -> ListContext {
        var context = ListContext()
        var entryNumber = 0
        for (index, list) in lists.filter({ $0.deletedAt == nil }).prefix(maxLists).enumerated() {
            let listRef = "l\(index + 1)"
            context.lists[listRef] = list
            var wireEntries: [ExistingList.Entry] = []
            let isPlaces = list.kind == .places
            // Places I've been to stay in: they're what I like (loved ones first).
            let mine = entries.filter { $0.listId == list.id && $0.deletedAt == nil }
            let open = mine.filter { !$0.isDone }
            let been = isPlaces
                ? mine.filter(\.isDone).sorted { ($0.lovedAt != nil ? 1 : 0, $0.doneAt ?? .distantPast) > ($1.lovedAt != nil ? 1 : 0, $1.doneAt ?? .distantPast) }
                    .prefix(maxBeenPerList)
                : []
            for entry in open + been {
                guard entryNumber < maxEntries else { break }
                entryNumber += 1
                let entryRef = "e\(entryNumber)"
                context.entries[entryRef] = entry
                var wire = ExistingList.Entry(ref: entryRef, text: entry.text, store: entry.store ?? "")
                if isPlaces {
                    wire.note = String((entry.note ?? "").prefix(200))
                    wire.type = entry.place?.category ?? ""
                    wire.been = entry.isDone || entry.lovedAt != nil
                    wire.loved = entry.lovedAt != nil
                }
                wire.details = ListFill.details(entry, features: list.features)
                wireEntries.append(wire)
            }
            context.wire.append(ExistingList(ref: listRef, name: list.name, kind: list.kind.rawValue,
                                             fields: ListFill.fields(list.features), entries: wireEntries))
        }
        return context
    }
}

/// Add to a list (maybe a new one), check something off, or take it off.
struct ListAction: Decodable, Equatable {
    enum Kind: String, Decodable { case add, check, remove, love, update }

    /// One of the list's own fields, by name (60).
    struct Field: Decodable, Equatable {
        var name: String
        var value: String
    }

    var type: Kind
    var listRef: String = ""
    var newList: String = ""
    var newListKind: String = "general"
    var entryRef: String = ""
    var text: String = ""
    var store: String = ""
    var note: String = ""
    // Add-ons (60): filled only for what that list has on; ListFill checks again.
    var price: Double = 0
    var forWho: String = ""
    var link: String = ""
    var quantity: Int = 0
    var tags: [String] = []
    var stage: String = ""
    var fields: [Field] = []
    var ingredients: [String] = []
    var steps: [String] = []
    var minutes: Int = 0
    var serves: Int = 0

    enum CodingKeys: String, CodingKey {
        case type, listRef, newList, newListKind, entryRef, text, store, note
        case price, forWho, link, quantity, tags, stage, fields, ingredients, steps, minutes, serves
    }

    init(type: Kind, listRef: String = "", newList: String = "", newListKind: String = "general",
         entryRef: String = "", text: String = "", store: String = "", note: String = "") {
        self.type = type
        self.listRef = listRef
        self.newList = newList
        self.newListKind = newListKind
        self.entryRef = entryRef
        self.text = text
        self.store = store
        self.note = note
    }

    // Every field but `type` may be missing.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(Kind.self, forKey: .type)
        listRef = try c.decodeIfPresent(String.self, forKey: .listRef) ?? ""
        newList = try c.decodeIfPresent(String.self, forKey: .newList) ?? ""
        newListKind = try c.decodeIfPresent(String.self, forKey: .newListKind) ?? "general"
        entryRef = try c.decodeIfPresent(String.self, forKey: .entryRef) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        store = try c.decodeIfPresent(String.self, forKey: .store) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        price = (try? c.decodeIfPresent(Double.self, forKey: .price)) ?? 0
        forWho = (try? c.decodeIfPresent(String.self, forKey: .forWho)) ?? ""
        link = (try? c.decodeIfPresent(String.self, forKey: .link)) ?? ""
        quantity = (try? c.decodeIfPresent(Int.self, forKey: .quantity)) ?? 0
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        stage = (try? c.decodeIfPresent(String.self, forKey: .stage)) ?? ""
        fields = (try? c.decodeIfPresent([Field].self, forKey: .fields)) ?? []
        ingredients = (try? c.decodeIfPresent([String].self, forKey: .ingredients)) ?? []
        steps = (try? c.decodeIfPresent([String].self, forKey: .steps)) ?? []
        minutes = (try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? 0
        serves = (try? c.decodeIfPresent(Int.self, forKey: .serves)) ?? 0
    }
}

/// One thing a capture did to a list.
struct ListChange: Identifiable {
    enum Kind { case added, checked, removed, loved, updated }

    var kind: Kind
    var list: ItemList
    /// The entry before (nil when it's new).
    var before: ListEntry?
    var after: ListEntry

    var id: String { after.id }
}

extension CaptureMapper {
    /// New lists to make, and what happens to entries. Unknown refs are skipped;
    /// a "new" list I already have by that name is reused.
    static func listChanges(
        _ actions: [ListAction], context: ListContext, existing: [ItemList], now: Date
    ) -> (newLists: [ItemList], changes: [ListChange]) {
        var newLists: [ItemList] = []
        var changes: [ListChange] = []
        var touched = Set<String>()

        func list(named name: String, kind: String) -> ItemList {
            let key = name.lowercased()
            if let mine = (existing + newLists).first(where: { $0.name.lowercased() == key }) { return mine }
            let madeKind = ItemList.Kind(rawValue: kind) ?? .general
            // A plain list with only the fields its things need (51): how many for things to
            // get, a place for places. Stores line on grocery lists.
            var made = ItemList(name: name, kind: madeKind, style: madeKind.defaultStyle)
            switch madeKind {
            case .shopping:
                made.addOns = ListAddOns(quantity: true)
                made.stores = []
            case .packing: made.addOns = ListAddOns(quantity: true)
            case .places: made.addOns = ListAddOns(place: true)
            case .ideas, .general: made.addOns = ListAddOns()
            }
            newLists.append(made)
            return made
        }

        /// A new entry on a list I have, or on a new one.
        func newEntry(_ action: ListAction, loved: Bool) -> ListChange? {
            let text = action.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let target: ItemList
            if let known = context.lists[action.listRef] {
                target = known
            } else if !action.newList.trimmingCharacters(in: .whitespaces).isEmpty {
                let kind = loved && action.newListKind == "general" ? "places" : action.newListKind
                target = list(named: action.newList.trimmingCharacters(in: .whitespaces), kind: kind)
            } else {
                return nil
            }
            var entry = ListEntry(
                listId: target.id, text: text,
                store: ItemStore.nonEmpty(action.store), note: ItemStore.nonEmpty(action.note),
                createdAt: now, updatedAt: now)
            ListFill.apply(action, to: &entry, features: target.features, now: now)
            if loved {
                entry.isDone = true
                entry.doneAt = now
                entry.lovedAt = now
            }
            return ListChange(kind: loved ? .loved : .added, list: target, before: nil, after: entry)
        }

        for action in actions {
            switch action.type {
            case .add:
                guard let change = newEntry(action, loved: false) else { continue }
                changes.append(change)
            case .love where context.entries[action.entryRef] == nil:
                // A place I loved that isn't on a list yet: added, already loved.
                guard let change = newEntry(action, loved: true) else { continue }
                changes.append(change)
            case .update:
                guard let entry = context.entries[action.entryRef], !touched.contains(entry.id),
                      let owner = context.lists.values.first(where: { $0.id == entry.listId }) else { continue }
                var after = entry
                let name = action.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { after.text = name }
                let note = action.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty { after.note = [entry.note, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
                ListFill.apply(action, to: &after, features: owner.features, now: now)
                guard after != entry else { continue }
                touched.insert(entry.id)
                after.updatedAt = now
                changes.append(ListChange(kind: .updated, list: owner, before: entry, after: after))
            case .check, .remove, .love:
                guard let entry = context.entries[action.entryRef], !touched.contains(entry.id),
                      let owner = context.lists.values.first(where: { $0.id == entry.listId }) else { continue }
                touched.insert(entry.id)
                var after = entry
                after.updatedAt = now
                let kind: ListChange.Kind
                switch action.type {
                case .remove:
                    after.deletedAt = now
                    kind = .removed
                case .love:
                    after.isDone = true
                    after.doneAt = entry.doneAt ?? now
                    after.lovedAt = entry.lovedAt ?? now
                    kind = .loved
                default:
                    after.isDone = true
                    after.doneAt = now
                    kind = .checked
                }
                changes.append(ListChange(kind: kind, list: owner, before: entry, after: after))
            }
        }
        return (newLists, changes)
    }
}

/// "Try Sunday in Brooklyn?" for a vague plan, from my place lists.
struct PlaceSuggestion: Identifiable, Equatable {
    /// The plan it's for.
    var itemId: String
    var entry: ListEntry
    var list: ItemList
    /// "on your to-try list", "Maya's favorite".
    var reason: String

    var id: String { itemId + entry.id }
}

/// What the backend sends: the index of the plan's action, and the entry.
struct SuggestionWire: Decodable, Equatable {
    var action: Int
    var entryRef: String
    var reason: String = ""

    enum CodingKeys: String, CodingKey { case action, entryRef, reason }

    init(action: Int, entryRef: String, reason: String = "") {
        self.action = action
        self.entryRef = entryRef
        self.reason = reason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        action = try c.decode(Int.self, forKey: .action)
        entryRef = try c.decode(String.self, forKey: .entryRef)
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
    }
}
