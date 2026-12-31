import Foundation

// MARK: - Home, calendar and reminders (part 3)

extension Links {
    /// The line under a row on Home, To-dos and the calendar: a to-do says what it's for,
    /// a plan with to-dos says how many are done ("3 of 4 ready").
    static func rowLine(for item: Item, links: [ThingLink], items: [Item]) -> String? {
        let todos = children(of: item.id, links: links, items: items).filter { $0.status != .dropped }
        if !todos.isEmpty {
            let done = todos.filter { $0.status == .done }.count
            return done == todos.count ? "🔗 All \(todos.count) ready" : "🔗 \(done) of \(todos.count) ready"
        }
        if let plan = parent(of: item.id, links: links, items: items) {
            // Steps across days: "🔗 Step 2 of 5 · For The move".
            if let step = stepNumber(of: item, links: links, items: items) {
                return "🔗 Step \(step.number) of \(step.total) · For \(plan.title)"
            }
            return "🔗 For \(plan.title)"
        }
        return nil
    }

    /// For the night-before reminder: "1 to-do still open", or nil when all are done.
    static func stillOpen(for item: Item, links: [ThingLink], items: [Item]) -> String? {
        let open = children(of: item.id, links: links, items: items).filter(isOpen)
        switch open.count {
        case 0: return nil
        case 1: return "1 to-do still open"
        default: return "\(open.count) to-dos still open"
        }
    }

    /// Habits linked to this plan: they log themselves when it's done.
    static func habits(linkedTo item: Item, links: [ThingLink], habits: [Habit]) -> [Habit] {
        let ids = Set(ends(linkedTo: .item(item.id), in: links).filter { $0.kind == .habit }.map(\.id))
        return habits.filter { ids.contains($0.id) }
    }
}

/// The habit days a done plan logged ("Call Mom" when Mom's birthday brunch was done), so
/// undoing the plan takes back only those, never a day I logged myself. Kept on this phone.
enum LinkedHabitLogs {
    private static let key = "linkedHabitLogs"

    static func load(_ defaults: UserDefaults) -> [String: [String]] {
        (defaults.dictionary(forKey: key) as? [String: [String]]) ?? [:]
    }

    /// "habitId day" pairs this item logged.
    static func logged(by itemId: String, _ defaults: UserDefaults) -> [String] {
        load(defaults)[itemId] ?? []
    }

    static func record(_ pairs: [String], for itemId: String, _ defaults: UserDefaults) {
        var all = load(defaults)
        if pairs.isEmpty { all[itemId] = nil } else { all[itemId] = pairs }
        // Only the latest few hundred are worth keeping.
        if all.count > 300 { all = Dictionary(uniqueKeysWithValues: all.suffix(300).map { ($0.key, $0.value) }) }
        defaults.set(all, forKey: key)
    }
}

extension Links {
    /// Little badges on a calendar block: up to 3 of what's linked (a habit's emoji, a list's
    /// icon, ☑️ for to-dos), then "+2".
    static func badges(_ things: [Thing], limit: Int = 3) -> (shown: [String], more: Int) {
        var glyphs: [String] = []
        for thing in things {
            let glyph: String
            switch thing {
            case .item(let item): glyph = item.status == .done ? "✅" : item.kind == .plan ? "📅" : "☑️"
            case .list(let list):
                let icon = list.icon ?? ""
                glyph = icon.unicodeScalars.first?.properties.isEmojiPresentation == true ? icon : "📋"
            case .entry: glyph = "📍"
            case .habit(let habit): glyph = habit.emoji
            }
            glyphs.append(glyph)
        }
        return (Array(glyphs.prefix(limit)), max(glyphs.count - limit, 0))
    }

    /// For a to-do with siblings: "2 of 5" in date order (steps across days).
    static func stepNumber(of item: Item, links: [ThingLink], items: [Item]) -> (number: Int, total: Int)? {
        guard let plan = parent(of: item.id, links: links, items: items) else { return nil }
        let steps = children(of: plan.id, links: links, items: items)
            .filter { $0.status != .dropped && $0.kind != .plan }
            .sorted { ($0.startAt ?? .distantFuture, $0.createdAt) < ($1.startAt ?? .distantFuture, $1.createdAt) }
        guard steps.count >= 3, let index = steps.firstIndex(where: { $0.id == item.id }) else { return nil }
        return (index + 1, steps.count)
    }
}
