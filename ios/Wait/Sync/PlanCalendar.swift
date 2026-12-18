import Foundation

/// A decided shared plan goes on my calendar when I'm going (34.27), and comes off when
/// I'm not, or it's cancelled. It's an ordinary plan on my list, with its own id, so it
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

    /// What should change, given my plans and what's on my list.
    static func steps(_ plans: [SharedPlan], items: [Item], made: Set<String>) -> [Step] {
        var steps: [Step] = []
        for plan in plans {
            let id = prefix(plan.id)
            let existing = items.first { $0.id.hasPrefix(id) && $0.deletedAt == nil }
            guard plan.state == .decided, plan.me.rsvp == .yes, var wanted = item(for: plan) else {
                if let existing, existing.status == .open { steps.append(.remove(existing.id)) }
                if existing == nil, made.contains(id), plan.state != .decided || plan.me.rsvp != .yes { steps.append(.forget(id)) }
                continue
            }
            if let existing {
                wanted.createdAt = existing.createdAt
                wanted.status = existing.status
                wanted.reminders = existing.reminders
                if existing.title != wanted.title || existing.startAt != wanted.startAt || existing.endAt != wanted.endAt
                    || existing.timePrecision != wanted.timePrecision || existing.location != wanted.location {
                    var changed = existing
                    changed.title = wanted.title
                    changed.startAt = wanted.startAt
                    changed.endAt = wanted.endAt
                    changed.timePrecision = wanted.timePrecision
                    changed.location = wanted.location
                    steps.append(.update(changed))
                }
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

    static func reconcile(_ plans: [SharedPlan], store: ItemStore) {
        var made = Set(UserDefaults.standard.stringArray(forKey: madeKey) ?? [])
        for step in steps(plans, items: store.items, made: made) {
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
