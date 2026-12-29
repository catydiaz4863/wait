import Foundation

/// Linked in the chat: "mom's brunch the 24th, need to order a cake and add the gift list"
/// makes the plan and links the rest to it; "take the gift list off it" unlinks; and wait.
/// can ask "For Mom's birthday brunch?" about something new. See Logic/Links.swift.

/// "link a1 a0" from the backend, already checked: a… is an action by index, i… an
/// item, l… a list, e… a list thing, h… a habit.
struct LinkActionWire: Decodable, Equatable {
    enum Kind: String, Decodable { case link, unlink, ask }

    var type: Kind
    var a: String
    var b: String
}

/// One link a capture made or took away: exactly how it was (nil: it's new), and how it is now.
struct LinkChange: Identifiable, Equatable {
    var before: ThingLink?
    var after: ThingLink

    var id: String { after.id }
    var isRemoval: Bool { after.deletedAt != nil }
}

/// "For Mom's birthday brunch?": something I just added that looks like it goes with a plan.
/// Nothing is linked unless I tap Yes. No: it's never asked about again.
struct LinkAsk: Identifiable, Equatable {
    /// What I added.
    let thing: ThingLink.End
    /// What it might be for.
    let other: ThingLink.End

    var id: String { "\(thing.kind):\(thing.id)?\(other.kind):\(other.id)" }
}

/// Pairs I said No to, so wait. never asks about them again. Kept on this phone.
enum LinkDeclines {
    private static let key = "linkDeclines"
    static let limit = 100

    static func load(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    static func add(_ a: ThingLink.End, _ b: ThingLink.End, _ defaults: UserDefaults = .standard) {
        var all = defaults.stringArray(forKey: key) ?? []
        let pair = Self.pair(a, b)
        guard !all.contains(pair) else { return }
        all.append(pair)
        defaults.set(Array(all.suffix(limit)), forKey: key)
    }

    /// The same pair whichever way round.
    static func pair(_ a: ThingLink.End, _ b: ThingLink.End) -> String {
        ["\(a.kind):\(a.id)", "\(b.kind):\(b.id)"].sorted().joined(separator: " ")
    }
}

/// The refs Claude sees ("i3", "l2", "e7", "h1"), both ways.
struct LinkRefs {
    private(set) var refFor: [ThingLink.End: String] = [:]
    private(set) var endFor: [String: ThingLink.End] = [:]

    init(context: [String: Item], lists: ListContext, habits: HabitContext) {
        for (ref, item) in context { add(ref, .item(item.id)) }
        for (ref, list) in lists.lists { add(ref, .list(list.id)) }
        for (ref, entry) in lists.entries { add(ref, .entry(entry.id)) }
        for (ref, habit) in habits.habits { add(ref, .habit(habit.id)) }
    }

    private mutating func add(_ ref: String, _ end: ThingLink.End) {
        refFor[end] = ref
        endFor[ref] = end
    }

    /// What's linked to this item, by the refs Claude sees. Things it can't see are left out.
    func linked(to item: Item, links: [ThingLink]) -> [String]? {
        let refs = Links.ends(linkedTo: .item(item.id), in: links).compactMap { refFor[$0] }
        return refs.isEmpty ? nil : Array(refs.prefix(20))
    }

    /// The pairs I said No to that Claude can see, as refs ("i3 i5").
    func declined(_ pairs: Set<String>) -> [String] {
        var out: [String] = []
        for (end, ref) in refFor {
            for (otherEnd, otherRef) in refFor where ref < otherRef && pairs.contains(LinkDeclines.pair(end, otherEnd)) {
                out.append("\(ref) \(otherRef)")
            }
        }
        return Array(out.sorted().prefix(LinkDeclines.limit))
    }
}

extension CaptureMapper {
    /// What the chat's links do, without saving anything: the links made or taken away,
    /// and what to ask about. `items`: mine plus the ones this capture made.
    static func linkSide(
        _ wires: [LinkActionWire], itemForAction: [Int: String], refs: LinkRefs, items: [Item],
        links: [ThingLink], now: Date
    ) -> (changes: [LinkChange], asks: [LinkAsk]) {
        func end(_ ref: String) -> ThingLink.End? {
            if ref.hasPrefix("a"), let index = Int(ref.dropFirst()) {
                return itemForAction[index].map { .item($0) }
            }
            return refs.endFor[ref]
        }
        var working = links.filter(\.isLive)
        var changes: [LinkChange] = []
        var asks: [LinkAsk] = []
        func record(_ change: LinkChange) {
            if let index = changes.firstIndex(where: { $0.after.id == change.after.id }) {
                changes[index].after = change.after
            } else {
                changes.append(change)
            }
            working.removeAll { $0.id == change.after.id }
            if change.after.isLive { working.append(change.after) }
        }
        for wire in wires {
            guard let a = end(wire.a), let b = end(wire.b), a != b else { continue }
            switch wire.type {
            case .link:
                let (from, to) = Links.direction(screen: b, picked: a, items: items)
                guard !Links.isLinked(from, to, in: working) else { continue }
                for old in Links.replaced(byLinking: from, to: to, in: working) {
                    var gone = old
                    gone.deletedAt = now
                    gone.updatedAt = now
                    record(LinkChange(before: old, after: gone))
                }
                record(LinkChange(before: nil, after: ThingLink(from: from, to: to, now: now)))
            case .unlink:
                for link in working where (link.from == a && link.to == b) || (link.from == b && link.to == a) {
                    var gone = link
                    gone.deletedAt = now
                    gone.updatedAt = now
                    record(LinkChange(before: link, after: gone))
                }
            case .ask:
                guard asks.isEmpty, !Links.isLinked(a, b, in: working) else { continue }
                asks.append(LinkAsk(thing: a, other: b))
            }
        }
        // A link made and taken off in the same message did nothing.
        changes.removeAll { $0.before == nil && !$0.after.isLive }
        return (changes, asks)
    }
}

extension CaptureMapper {
    /// The name of a linked thing, as it is now ("Mom's birthday brunch", "Gift ideas").
    static func linkName(
        _ end: ThingLink.End, items: [Item], lists: [ItemList], entries: [ListEntry], habits: [Habit]
    ) -> String? {
        switch end.kind {
        case .item: return items.first { $0.id == end.id }?.title
        case .list: return lists.first { $0.id == end.id }?.name
        case .entry: return entries.first { $0.id == end.id }?.text
        case .habit: return habits.first { $0.id == end.id }.map { "\($0.emoji) \($0.name)" }
        }
    }

    /// "🔗 Order the cake, for Mom's birthday brunch" or "Took Gift ideas off Mom's birthday brunch".
    static func linkLine(
        _ change: LinkChange, items: [Item], lists: [ItemList], entries: [ListEntry], habits: [Habit]
    ) -> String? {
        func name(_ end: ThingLink.End) -> String? {
            linkName(end, items: items, lists: lists, entries: entries, habits: habits)
        }
        guard let from = name(change.after.from), let to = name(change.after.to) else { return nil }
        if change.isRemoval { return "Took \(from) off \(to). It's still there, just not linked." }
        if change.after.fromKind == .entry { return "📍 \(from), picked for \(to)" }
        return "🔗 \(from), for \(to)"
    }
}
