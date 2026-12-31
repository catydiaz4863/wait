import Foundation

/// A decided shared plan goes on my calendar when I'm going or maybe (34.27, 36.1), stays
/// crossed out when I can't go (unless I'd rather it come off), and comes off when it's
/// cancelled. It's an ordinary plan on my list, with its own id, so it
/// shows on Home and the calendar like everything else. Made once: if I delete it, it
/// stays deleted.
@MainActor
enum PlanCalendar {
    /// People only vote on a start time, so the plan lasts this long.
    static let length: TimeInterval = 2 * 3600
    private static let madeKey = "sharedPlanItemsMade"

    /// Each plan's item starts with this. A new one gets a new ending, because a deleted
    /// item keeps its id (so the delete reaches the backup).
    static func prefix(_ planId: String) -> String { "shared-\(planId)-" }
    /// On my calendar from an occasion: it gets the sparkle (37.9).
    static func isOccasion(_ item: Item) -> Bool { item.id.hasPrefix("shared-") }

    enum Step: Equatable {
        case make(Item)
        case update(Item)
        case remove(String)
        /// Not going anymore: if I say yes again, it goes back on.
        case forget(String)
    }

    /// What should change, given my plans and what's on my list (36.1):
    /// - Yes: a plan on my calendar. Maybe: the same, as a maybe (striped, a soft ask).
    /// - Can't go: crossed out and off Home (`keepCantGo`), or off my calendar.
    /// - No answer yet: nothing here; the calendar shows it as an outline to answer.
    static func steps(_ plans: [SharedPlan], items: [Item], made: Set<String>, keepCantGo: Bool = true) -> [Step] {
        var steps: [Step] = []
        for plan in plans {
            let id = prefix(plan.id)
            let existing = items.first { $0.id.hasPrefix(id) && $0.deletedAt == nil }
            let answer = plan.me.rsvp
            let keepsNo = answer == .no && keepCantGo
            guard plan.state == .decided, answer == .yes || answer == .maybe || keepsNo, var wanted = item(for: plan) else {
                if let existing, existing.status == .open || existing.crossedOut == true { steps.append(.remove(existing.id)) }
                if existing == nil, made.contains(id) { steps.append(.forget(id)) }
                continue
            }
            if answer == .maybe { wanted.firmness = .tentative }
            if keepsNo {
                wanted.status = .dropped
                wanted.crossedOut = true
            }
            if let existing {
                var changed = existing
                changed.title = wanted.title
                changed.startAt = wanted.startAt
                changed.endAt = wanted.endAt
                changed.timePrecision = wanted.timePrecision
                changed.location = wanted.location
                changed.firmness = wanted.firmness
                if keepsNo {
                    changed.status = .dropped
                    changed.crossedOut = true
                } else if existing.crossedOut == true {
                    // Going again after Can't go: back on, like new.
                    changed.status = .open
                    changed.crossedOut = nil
                }
                if changed != existing { steps.append(.update(changed)) }
            } else if !made.contains(id) {
                steps.append(.make(wanted))
            }
        }
        return steps
    }

    static func item(for plan: SharedPlan) -> Item? {
        guard let start = plan.start else { return nil }
        var item = Item(title: plan.fullTitle)
        item.id = prefix(plan.id) + String(UUID().uuidString.prefix(8)).lowercased()
        item.kind = .plan
        item.importance = .must
        item.firmness = .locked
        item.startAt = start.date
        if start.allDay {
            item.timePrecision = .day
        } else {
            item.timePrecision = .exact
            item.endAt = start.date.addingTimeInterval(length)
        }
        item.location = plan.address ?? plan.final.place?.label
        item.note = plan.isHost ? "Your occasion 🎊" : "\(plan.host.name)'s occasion 🎊"
        return item
    }

    /// "Take it off": off my calendar, and it doesn't come back crossed out.
    static func takeOff(_ planId: String, store: ItemStore) {
        let id = prefix(planId)
        if let item = store.items.first(where: { $0.id.hasPrefix(id) }) { store.delete(item) }
        var made = Set(UserDefaults.standard.stringArray(forKey: madeKey) ?? [])
        made.insert(id)
        UserDefaults.standard.set(Array(made), forKey: madeKey)
    }

    /// Off an occasion because the host and I parted ways (block or unfriend): its plan
    /// leaves my calendar, as if it never existed. It isn't in my plans anymore, so it
    /// isn't made again.
    static func removeGone(_ planIds: [String], store: ItemStore) {
        guard !planIds.isEmpty else { return }
        let prefixes = planIds.map(prefix)
        for item in store.items where item.deletedAt == nil && prefixes.contains(where: { item.id.hasPrefix($0) }) {
            store.delete(item)
        }
    }

    /// Going again after taking it off: it can go back on.
    static func allowAgain(_ planId: String) {
        var made = Set(UserDefaults.standard.stringArray(forKey: madeKey) ?? [])
        guard made.remove(prefix(planId)) != nil else { return }
        UserDefaults.standard.set(Array(made), forKey: madeKey)
    }

    static func reconcile(_ plans: [SharedPlan], store: ItemStore) {
        var made = Set(UserDefaults.standard.stringArray(forKey: madeKey) ?? [])
        for step in steps(plans, items: store.items, made: made, keepCantGo: CantGo.keepsWithoutAsking) {
            switch step {
            case .make(let item):
                store.add([item], detail: "shared plan")
                made.insert(String(item.id.dropLast(8)))
            case .update(let item):
                store.update(item)
            case .remove(let id):
                if let item = store.items.first(where: { $0.id == id }) { store.delete(item) }
            case .forget(let prefix):
                made.remove(prefix)
            }
        }
        made.formIntersection(plans.map { prefix($0.id) })
        UserDefaults.standard.set(Array(made), forKey: madeKey)
    }
}
