import Foundation
import GRDB

/// Linked: what goes with what. Links sync like lists and habits; removing one never
/// deletes anything. See Logic/Links.swift for the rules.
extension ItemStore {
    /// What's linked to this thing, in the order its Linked section shows them.
    func linked(to end: ThingLink.End) -> [Links.Thing] {
        Links.sorted(Links.resolve(
            Links.ends(linkedTo: end, in: links), items: items, lists: lists, entries: entries, habits: habits))
    }

    /// The plan (or to-do) this item is for.
    func plan(for item: Item) -> Item? {
        Links.parent(of: item.id, links: links, items: items)
    }

    /// The to-dos added to this plan.
    func linkedTodos(of item: Item) -> [Item] {
        Links.children(of: item.id, links: links, items: items)
    }

    /// For a list: the things on it that plans picked ("Snooze" → Mom's birthday brunch).
    func plannedEntries(of list: ItemList) -> [Links.Planned] {
        entries.filter { $0.listId == list.id }.compactMap { entry -> Links.Planned? in
            let planned = linked(to: .entry(entry.id)).compactMap { thing -> Item? in
                if case .item(let item) = thing { return item }
                return nil
            }
            return planned.isEmpty ? nil : Links.Planned(entry: entry, items: planned)
        }
    }

    /// Plans and to-dos linked to this list or to something on it (asked about before deleting it).
    func linkedItemCount(of list: ItemList) -> Int {
        var ids = Set<String>()
        for thing in linked(to: .list(list.id)) {
            if case .item(let item) = thing { ids.insert(item.id) }
        }
        for planned in plannedEntries(of: list) {
            ids.formUnion(planned.items.map(\.id))
        }
        return ids.count
    }

    /// `picked` was chosen from `screen`'s Linked section (or Link to…): linked the right way round.
    func link(_ picked: ThingLink.End, with screen: ThingLink.End) {
        let (from, to) = Links.direction(screen: screen, picked: picked, items: items)
        link(from: from, to: to)
    }

    /// Links `from` onto `to`. A to-do or plan is for one thing: its old one goes.
    func link(from: ThingLink.End, to: ThingLink.End) {
        guard from != to, !Links.isLinked(from, to, in: links) else { return }
        let now = clock()
        let replaced = Links.replaced(byLinking: from, to: to, in: links)
        write { db in
            for old in replaced {
                var gone = old
                gone.deletedAt = now
                gone.updatedAt = now
                try Self.saveRecord(gone, db)
            }
            // Linked before and removed: the same record comes back.
            if var existing = try ThingLink.fetchOne(db, key: ThingLink.id(from: from, to: to)) {
                existing.deletedAt = nil
                existing.updatedAt = now
                try Self.saveRecord(existing, db)
            } else {
                try Self.saveRecord(ThingLink(from: from, to: to, now: now), db)
            }
        }
    }

    /// Takes the link between these two away, whichever way it goes. Both stay.
    func unlink(_ a: ThingLink.End, _ b: ThingLink.End) {
        let doomed = links.filter { ($0.from == a && $0.to == b) || ($0.from == b && $0.to == a) }
        guard !doomed.isEmpty else { return }
        let now = clock()
        write { db in
            for link in doomed {
                var gone = link
                gone.deletedAt = now
                gone.updatedAt = now
                try Self.saveRecord(gone, db)
            }
        }
    }

    /// A to-do typed in a plan's Linked section. No date: it waits in my to-dos in the days before.
    @discardableResult
    func addTodo(_ title: String, for plan: Item) -> Item? {
        guard let title = Self.nonEmpty(title) else { return nil }
        var todo = Item(title: title)
        todo.area = plan.area
        add(todo)
        link(from: .item(todo.id), to: .item(plan.id))
        return todo
    }

    // MARK: - Pick from a list

    /// The list thing this plan's place was picked from, if it's still linked.
    func pickedEntry(for itemId: String) -> ListEntry? {
        for thing in linked(to: .item(itemId)) {
            if case .entry(let entry, _) = thing { return entry }
        }
        return nil
    }

    /// The place came from this list thing (or nil: typed or searched). Another spot picked
    /// before goes back to not planned on its list.
    func setPickedEntry(_ entry: ListEntry?, for itemId: String) {
        let item = ThingLink.End.item(itemId)
        let now = clock()
        let old = links.filter { $0.isLive && $0.to == item && $0.fromKind == .entry && $0.fromId != entry?.id }
        let isNew = entry.map { !Links.isLinked(.entry($0.id), item, in: links) } ?? false
        guard !old.isEmpty || isNew else { return }
        write { db in
            for link in old {
                var gone = link
                gone.deletedAt = now
                gone.updatedAt = now
                try Self.saveRecord(gone, db)
            }
            guard let entry, isNew else { return }
            let from = ThingLink.End.entry(entry.id)
            if var existing = try ThingLink.fetchOne(db, key: ThingLink.id(from: from, to: item)) {
                existing.deletedAt = nil
                existing.updatedAt = now
                try Self.saveRecord(existing, db)
            } else {
                try Self.saveRecord(ThingLink(from: from, to: item, now: now), db)
            }
        }
    }

    // MARK: - When plans change

    /// "Move them before": open to-dos that land after the plan go to the day before it.
    func moveBefore(_ todos: [Item], plan: Item) {
        for todo in todos {
            guard let moved = Links.movedBefore(todo, plan: plan, now: clock(), calendar: calendar) else { continue }
            update(moved)
        }
    }
}

extension ItemStore {
    /// Save on a create or edit screen: its Linked changes, now that `screen` exists.
    func apply(_ draft: LinkDraft, to screen: ThingLink.End) {
        for end in draft.removed {
            unlink(screen, end)
        }
        for end in draft.added {
            if draft.movesBefore.contains(end) {
                let (from, to) = Links.direction(screen: screen, picked: end, items: items)
                if from.kind == .item, to.kind == .item,
                   let child = items.first(where: { $0.id == from.id }),
                   let plan = items.first(where: { $0.id == to.id }),
                   Links.landsAfter(child, plan: plan, calendar: calendar) {
                    moveBefore([child], plan: plan)
                }
            }
            link(end, with: screen)
        }
        if screen.kind == .item, let plan = items.first(where: { $0.id == screen.id }) {
            for title in draft.newTodos {
                addTodo(title, for: plan)
            }
        }
    }
}
