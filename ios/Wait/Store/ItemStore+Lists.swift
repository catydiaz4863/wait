import Foundation
import UIKit
import GRDB

/// Lists: groceries, restaurants to try, packing… Same rules as items: every
/// change is saved, marked for sync, and deletes are soft so they reach the backup.
extension ItemStore {
    // MARK: Reading

    /// What's on a list: open things first (oldest first), then the checked-off ones.
    func entries(in list: ItemList) -> [ListEntry] {
        let mine = entries.filter { $0.listId == list.id }
        return mine.filter { !$0.isDone } + mine.filter(\.isDone).sorted { ($0.doneAt ?? $0.updatedAt) > ($1.doneAt ?? $1.updatedAt) }
    }

    func openCount(in list: ItemList) -> Int {
        entries.filter { $0.listId == list.id && !$0.isDone }.count
    }

    // MARK: Lists

    @discardableResult
    func createList(name: String, kind: ItemList.Kind = .general, icon: String? = nil,
                    addOns: ListAddOns? = nil, keepsDone: Bool? = nil, stores: Bool? = nil) -> ItemList {
        var list = ItemList(name: name.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, icon: icon,
                            style: keepsDone.map { $0 ? .keep : .gone } ?? kind.defaultStyle, addOns: addOns)
        if stores ?? (kind == .shopping) { list.stores = [] }
        write { db in try list.insert(db) }
        return list
    }

    /// ••• › List settings (51.7): what each thing can have, 📒 Keep what's done and 📍 Pops up
    /// at stores. Turning one off hides it; nothing on the list is lost.
    func setFields(_ addOns: ListAddOns, keepsDone: Bool, popsUp: Bool, of list: ItemList) {
        guard var changed = lists.first(where: { $0.id == list.id }) else { return }
        var picked = addOns
        picked.ratings = Array(addOns.ratings.prefix(ListAddOns.maxRatings))
        changed.addOns = picked
        changed.style = keepsDone ? .keep : .gone
        changed.stores = popsUp ? (changed.stores ?? []) : nil
        update(changed)
        if let stages = picked.liveStages { matchDoneness(in: list.id, to: stages) }
    }

    /// A stage turned from Show to Fold or Hide (or back): its things follow, so done-ness
    /// always matches how they show.
    func matchDoneness(in listId: String, to stages: [ListStage], now: Date = Date()) {
        let off = entries.filter { $0.listId == listId && $0.stage != nil }.compactMap { entry -> ListEntry? in
            guard let stage = stages.first(where: { $0.id == entry.stage }), stage.finished != entry.isDone else { return nil }
            var changed = entry
            changed.isDone = stage.finished
            changed.doneAt = stage.finished ? now : nil
            changed.doneBy = stage.finished ? personKey : nil
            changed.updatedAt = now
            return changed
        }
        guard !off.isEmpty else { return }
        write { db in
            for entry in off { try Self.saveRecord(entry, db) }
        }
    }

    /// The same, for fields only (the chat, tests).
    func setAddOns(_ addOns: ListAddOns, of list: ItemList) {
        guard let current = lists.first(where: { $0.id == list.id }) else { return }
        setFields(addOns, keepsDone: current.keepsDone, popsUp: current.stores != nil, of: current)
    }

    /// Old lists become plain lists (51.8), once, with no questions: only the fields
    /// something on them already uses stay on, done things keep doing what they did, and
    /// grocery lists keep their stores line. Only my own lists: a friend's is theirs.
    func moveOverLists() {
        let mine = lists.filter { list in
            list.deletedAt == nil && list.addOns == nil && (share(for: list.id)?.isMine ?? true)
        }
        guard !mine.isEmpty else { return }
        let all = entries
        write { db in
            for list in mine {
                var moved = list
                moved.addOns = ListAddOns.used(by: all.filter { $0.listId == list.id }, in: list)
                moved.style = list.type
                if list.kind == .shopping, list.stores == nil { moved.stores = [] }
                try Self.saveRecord(moved, db)
            }
        }
    }

    /// My rating on one scale (nil takes it off). Votes: 👍 on or off.
    func rate(_ entry: ListEntry, _ scale: RatingScale, _ value: Int?, as person: String, now: Date = Date()) {
        guard let current = entries.first(where: { $0.id == entry.id }) else { return }
        if person == personKey, rowsRatings(current.listId) {
            let all = ListItems.rated(current.ratings, scale: scale, value: value, person: person)
            setMyRatings(current, all?[person] ?? [:], now: now)
            return
        }
        var changed = current
        changed.ratings = ListItems.rated(current.ratings, scale: scale, value: value, person: person)
        if value != nil { changed.ratedAt = now }
        changed.updatedAt = now
        write { db in try Self.saveRecord(changed, db) }
    }

    /// "How was it?" saved (48.6): done, with my ratings, together or not, and a note.
    func finish(_ entry: ListEntry, ratings: [String: Int], together: Bool?, note: String?,
                as person: String, now: Date = Date()) {
        guard let current = entries.first(where: { $0.id == entry.id }) else { return }
        var changed = current
        // On a staged list (55.6) its stage says whether it's done, not the rating.
        let staged = lists.first(where: { $0.id == current.listId })?.features.liveStages != nil
        if !changed.isDone, !staged {
            changed.isDone = true
            changed.doneAt = now
            changed.doneBy = person
        }
        let mine = ratings.filter { $0.value > 0 }
        // Shared (54): my rating goes up as my own row, after this.
        let ownRow = person == personKey && rowsRatings(current.listId)
        if !ownRow {
            var all = current.ratings ?? [:]
            all[person] = mine.isEmpty ? nil : mine
            changed.ratings = all.isEmpty ? nil : all
            if !mine.isEmpty { changed.ratedAt = now }
        }
        changed.together = together
        if let note = Self.nonEmpty(note) {
            changed.note = [Self.nonEmpty(current.note), note].compactMap { $0 }.joined(separator: "\n")
        }
        changed.updatedAt = now
        write { db in try Self.saveRecord(changed, db) }
        if ownRow {
            var values = ListItems.mine(current.ratings, me: person)
            for (scale, value) in ratings { values[scale] = value > 0 ? value : nil }
            setMyRatings(changed, values, now: now)
        }
    }

    /// Hold a list › Pin (48.1).
    func setPinned(_ list: ItemList, _ pinned: Bool, now: Date = Date()) {
        var changed = list
        changed.pinnedAt = pinned ? (list.pinnedAt ?? now) : nil
        update(changed)
    }

    /// When the list or anything on it last changed: "updated today" (48.16).
    func lastChange(of list: ItemList) -> Date {
        entries.filter { $0.listId == list.id }.map(\.updatedAt).reduce(list.updatedAt, max)
    }

    func update(_ list: ItemList) {
        var changed = list
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    /// Undo after a swipe or Select delete (50.8): the list and what was deleted with it.
    func restore(_ listId: String, deletedAt stamp: Date, now: Date = Date()) {
        write { db in
            try db.execute(sql: "UPDATE itemList SET deletedAt = NULL, updatedAt = ?, needsSync = 1 WHERE id = ? AND deletedAt = ?",
                           arguments: [now, listId, stamp])
            try db.execute(sql: "UPDATE listEntry SET deletedAt = NULL, updatedAt = ?, needsSync = 1 WHERE listId = ? AND deletedAt = ?",
                           arguments: [now, listId, stamp])
        }
    }

    /// Deletes the list and everything on it.
    @discardableResult
    func delete(_ list: ItemList, at stamp: Date = Date()) -> Date {
        let doomed = entries.filter { $0.listId == list.id }
        write { db in
            var gone = list
            gone.deletedAt = stamp
            gone.updatedAt = stamp
            try Self.saveRecord(gone, db)
            for entry in doomed {
                var goneEntry = entry
                goneEntry.deletedAt = stamp
                goneEntry.updatedAt = stamp
                try Self.saveRecord(goneEntry, db)
            }
        }
        return stamp
    }

    // MARK: Entries

    @discardableResult
    func addEntry(_ text: String, to list: ItemList, store: String? = nil, note: String? = nil) -> ListEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var entry = ListEntry(listId: list.id, text: trimmed, store: Self.nonEmpty(store), note: Self.nonEmpty(note))
        entry.addedBy = personKey
        write { db in try entry.insert(db) }
        return entry
    }

    /// 📸 Something for a diary's day (65): a picture, words, or both. The title can be
    /// empty. The picture is made small and saved on this phone (ListPhotos).
    @discardableResult
    func addDiaryEntry(to list: ItemList, title: String = "", note: String? = nil, image: UIImage? = nil,
                       day: Date = Date(), tags: [String]? = nil) -> ListEntry? {
        let photo = image.flatMap { ListPhotos.save($0) }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = Self.nonEmpty(note?.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty || words != nil || photo != nil else { return nil }
        var entry = ListEntry(listId: list.id, text: text, note: words)
        entry.photo = photo
        entry.day = Habits.dayKey(day, calendar: .current)
        entry.tags = tags.flatMap { $0.isEmpty ? nil : $0 }
        entry.addedBy = personKey
        write { db in try entry.insert(db) }
        DiaryNotifications.sync()
        return entry
    }

    func update(_ entry: ListEntry) {
        var changed = entry
        changed.store = Self.nonEmpty(entry.store)
        changed.note = Self.nonEmpty(entry.note)
        changed.link = Self.nonEmpty(entry.link)
        changed.forWho = Self.nonEmpty(entry.forWho)
        // No one named: it's not hidden from anyone.
        if changed.forWho == nil { changed.forAccount = nil }
        changed.tags = entry.tags.flatMap { $0.isEmpty ? nil : $0 }
        changed.quantity = entry.quantity.flatMap { $0 > 1 ? $0 : nil }
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    /// Into a stage (55): a finished one counts as done (it folds, and on a list that
    /// doesn't keep what's done, leaves the next day); any other, not done.
    func setStage(_ entry: ListEntry, _ stage: ListStage, now: Date = Date()) {
        guard var changed = entries.first(where: { $0.id == entry.id }) else { return }
        changed.stage = stage.id
        if stage.finished != changed.isDone {
            changed.isDone = stage.finished
            changed.doneAt = stage.finished ? now : nil
            changed.doneBy = stage.finished ? personKey : nil
        }
        changed.updatedAt = now
        write { db in try Self.saveRecord(changed, db) }
    }

    /// Where checking something off takes it on a staged list.
    static func checkStage(_ entry: ListEntry, _ stages: [ListStage]) -> ListStage? {
        if let fold = stages.first(where: { $0.look == .fold }) { return fold }
        guard let now = ListStages.current(entry, in: stages) else { return nil }
        if let next = ListStages.next(after: now, in: stages), next.look != .hide { return next }
        return now
    }

    /// "+1 Cooked it" (55.8): one more time done. The count goes up and its stage stays,
    /// except the first time from the first stage ("Want to try" → "Made it").
    func didAgain(_ entry: ListEntry, now: Date = Date()) {
        guard var changed = entries.first(where: { $0.id == entry.id }) else { return }
        changed.timesDone = (changed.timesDone ?? 0) + 1
        changed.lastDoneAt = now
        if let stages = lists.first(where: { $0.id == entry.listId })?.features.liveStages,
           let current = ListStages.current(changed, in: stages), current.id == stages.first?.id,
           let next = ListStages.next(after: current, in: stages), next.look != .hide {
            changed.stage = next.id
            if next.finished != changed.isDone {
                changed.isDone = next.finished
                changed.doneAt = next.finished ? now : nil
                changed.doneBy = next.finished ? personKey : nil
            }
        }
        changed.updatedAt = now
        write { db in try Self.saveRecord(changed, db) }
    }

    func toggle(_ entry: ListEntry) {
        // With stages (55): checking off is the first Fold stage (else the next one along,
        // never straight into a hidden one); unchecking, the first.
        if let stages = lists.first(where: { $0.id == entry.listId })?.features.liveStages,
           let stage = entry.isDone ? stages.first(where: { !$0.finished }) : Self.checkStage(entry, stages) {
            setStage(entry, stage)
            return
        }
        var changed = entry
        changed.isDone.toggle()
        changed.doneAt = changed.isDone ? Date() : nil
        changed.doneBy = changed.isDone ? personKey : nil
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    /// "♥ Loved it": been there, and loved it. Taking the heart off keeps it as been.
    func setLoved(_ entry: ListEntry, _ loved: Bool, now: Date = Date()) {
        var changed = entry
        if loved {
            changed.isDone = true
            changed.doneAt = entry.doneAt ?? now
            changed.lovedAt = entry.lovedAt ?? now
        } else {
            changed.lovedAt = nil
        }
        changed.updatedAt = now
        write { db in try Self.saveRecord(changed, db) }
    }

    func delete(_ entry: ListEntry) {
        var gone = entry
        gone.deletedAt = Date()
        gone.updatedAt = Date()
        write { db in try Self.saveRecord(gone, db) }
    }

    // MARK: Plans meet lists

    /// "How was it?" answered: the place comes off the to-try list, and if I loved it,
    /// goes on Favorites (made the first time).
    func finishVisit(_ visit: PlanLinks.Visit, loved: Bool) {
        if let plan = items.first(where: { $0.id == visit.plan.id }), plan.status == .open {
            complete(plan)  // it happened
        }
        if !visit.entry.isDone { toggle(visit.entry) }
        guard loved else { return }
        let favorites = lists.first { $0.name.lowercased() == PlanLinks.favoritesName.lowercased() }
            ?? createList(name: PlanLinks.favoritesName, kind: .places, icon: "heart")
        let already = entries.contains {
            $0.listId == favorites.id && $0.text.lowercased() == visit.entry.text.lowercased()
        }
        if !already { addEntry(visit.entry.text, to: favorites, note: visit.entry.note) }
    }

    /// "Go here" on a suggestion: the plan gets that place.
    func choose(_ suggestion: PlaceSuggestion) {
        guard let item = items.first(where: { $0.id == suggestion.itemId }) else { return }
        var changed = item
        changed.location = suggestion.entry.place?.label ?? suggestion.entry.text
        changed.place = suggestion.entry.place
        update(changed)
    }

    /// "Save to try" on a new place: onto my to-try list (made if I have none),
    /// with the place. Nil if it's already there.
    @discardableResult
    func saveToTry(_ place: Place) -> ItemList? {
        let list = Discover.saveList(for: place, lists: lists)
            ?? createList(name: Discover.newListName(for: place), kind: .places)
        guard !entries.contains(where: { $0.listId == list.id && Discover.isKnown(place, known: [$0]) }),
              var entry = addEntry(place.name, to: list) else { return nil }
        entry.place = place
        update(entry)
        return list
    }

    /// "Go here": the plan happens at this place.
    func goHere(_ itemId: String, place: Place) {
        guard var item = items.first(where: { $0.id == itemId }) else { return }
        item.location = place.label
        item.place = place
        update(item)
    }

    /// Removes the checked-off things from a list. Places I loved stay: they're my taste.
    func clearDone(in list: ItemList) {
        let stamp = Date()
        let done = entries.filter { $0.listId == list.id && $0.isDone && $0.lovedAt == nil }
        guard !done.isEmpty else { return }
        write { db in
            for entry in done {
                var gone = entry
                gone.deletedAt = stamp
                gone.updatedAt = stamp
                try Self.saveRecord(gone, db)
            }
        }
    }

    // MARK: Helpers

    /// Saves a changed list or entry and marks it for the next sync.
    static func saveRecord<Record: PersistableRecord & Identifiable>(_ record: Record, _ db: Database) throws
    where Record.ID == String {
        try record.save(db)
        try db.execute(
            sql: "UPDATE \(Record.databaseTableName) SET needsSync = 1 WHERE id = ?", arguments: [record.id])
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
