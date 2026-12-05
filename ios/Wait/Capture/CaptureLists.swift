import Foundation

/// The list side of a capture: what my lists look like to Claude, what it wants
/// done to them, and turning that into changes. Pure, unit-tested.

/// One of my lists as Claude sees it: name, kind and what's still on it.
/// Checked-off things and notes stay on the phone.
struct ExistingList: Encodable, Equatable {
    struct Entry: Encodable, Equatable {
        var ref: String
        var text: String
        var store: String
        /// Only for place lists ("brunch, Ana recommended"), so suggestions can use it.
        var note: String = ""
    }

    var ref: String
    var name: String
    var kind: String
    var entries: [Entry]
}

/// My lists with short refs ("l2" for a list, "e7" for an entry).
struct ListContext {
    var lists: [String: ItemList] = [:]
    var entries: [String: ListEntry] = [:]
    var wire: [ExistingList] = []

    static let maxLists = 40
    static let maxEntries = 250

    static func build(lists: [ItemList], entries: [ListEntry]) -> ListContext {
        var context = ListContext()
        var entryNumber = 0
        for (index, list) in lists.filter({ $0.deletedAt == nil }).prefix(maxLists).enumerated() {
            let listRef = "l\(index + 1)"
            context.lists[listRef] = list
            var wireEntries: [ExistingList.Entry] = []
            for entry in entries where entry.listId == list.id && !entry.isDone && entry.deletedAt == nil {
                guard entryNumber < maxEntries else { break }
                entryNumber += 1
                let entryRef = "e\(entryNumber)"
                context.entries[entryRef] = entry
                let note = list.kind == .places ? String((entry.note ?? "").prefix(200)) : ""
                wireEntries.append(ExistingList.Entry(ref: entryRef, text: entry.text, store: entry.store ?? "", note: note))
            }
            context.wire.append(ExistingList(ref: listRef, name: list.name, kind: list.kind.rawValue, entries: wireEntries))
        }
        return context
    }
}

/// Add to a list (maybe a new one), check something off, or take it off.
struct ListAction: Decodable, Equatable {
    enum Kind: String, Decodable { case add, check, remove }

    var type: Kind
    var listRef: String = ""
    var newList: String = ""
    var newListKind: String = "general"
    var entryRef: String = ""
    var text: String = ""
    var store: String = ""
    var note: String = ""

    enum CodingKeys: String, CodingKey { case type, listRef, newList, newListKind, entryRef, text, store, note }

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
    }
}

/// One thing a capture did to a list.
struct ListChange: Identifiable {
    enum Kind { case added, checked, removed }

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
            let made = ItemList(name: name, kind: ItemList.Kind(rawValue: kind) ?? .general)
            newLists.append(made)
            return made
        }

        for action in actions {
            switch action.type {
            case .add:
                let text = action.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let target: ItemList
                if let known = context.lists[action.listRef] {
                    target = known
                } else if !action.newList.trimmingCharacters(in: .whitespaces).isEmpty {
                    target = list(named: action.newList.trimmingCharacters(in: .whitespaces), kind: action.newListKind)
                } else {
                    continue
                }
                let entry = ListEntry(
                    listId: target.id, text: text,
                    store: ItemStore.nonEmpty(action.store), note: ItemStore.nonEmpty(action.note),
                    createdAt: now, updatedAt: now)
                changes.append(ListChange(kind: .added, list: target, before: nil, after: entry))
            case .check, .remove:
                guard let entry = context.entries[action.entryRef], !touched.contains(entry.id),
                      let owner = context.lists.values.first(where: { $0.id == entry.listId }) else { continue }
                touched.insert(entry.id)
                var after = entry
                after.updatedAt = now
                if action.type == .check {
                    after.isDone = true
                    after.doneAt = now
                } else {
                    after.deletedAt = now
                }
                changes.append(ListChange(kind: action.type == .check ? .checked : .removed, list: owner, before: entry, after: after))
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
    /// "on your to-try list", "Ana's favorite".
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
