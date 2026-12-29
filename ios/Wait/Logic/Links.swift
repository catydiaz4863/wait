import Foundation

/// Linked: what goes with what, seen from either side. Pure logic, unit-tested.
///
/// The rules (from the edge-cases doc):
/// - A to-do or plan is for one thing: linking it to another plan replaces the one it was for.
///   Lists, list things and habits can be linked to many.
/// - A screen shows only what's linked to it directly, never two steps away.
/// - Removing a link never deletes anything, and links to deleted things just stop showing.
/// - A plan that already happened can still get links (for history), but not a to-do
///   dated after it.
enum Links {
    /// One linked thing, ready to show.
    enum Thing: Identifiable, Equatable {
        case item(Item)
        case list(ItemList)
        case entry(ListEntry, list: ItemList?)
        case habit(Habit)

        var end: ThingLink.End {
            switch self {
            case .item(let item): return .item(item.id)
            case .list(let list): return .list(list.id)
            case .entry(let entry, _): return .entry(entry.id)
            case .habit(let habit): return .habit(habit.id)
            }
        }

        var id: String { "\(end.kind.rawValue)-\(end.id)" }

        var title: String {
            switch self {
            case .item(let item): return item.title
            case .list(let list): return list.name
            case .entry(let entry, _): return entry.text
            case .habit(let habit): return habit.name
            }
        }
    }

    /// A thing on a list that plans picked ("Snooze" → Mom's birthday brunch).
    struct Planned: Identifiable, Equatable {
        let entry: ListEntry
        let items: [Item]
        var id: String { entry.id }
    }

    /// Show this many, then "See all".
    static let shownLimit = 5

    // MARK: - Reading

    /// What's linked to `end` (either direction), each once, live links only.
    static func ends(linkedTo end: ThingLink.End, in links: [ThingLink]) -> [ThingLink.End] {
        var seen = Set<ThingLink.End>()
        var out: [ThingLink.End] = []
        for link in links where link.isLive {
            guard let other = link.other(than: end), other != end, seen.insert(other).inserted else { continue }
            out.append(other)
        }
        return out
    }

    /// The things behind `ends`. Deleted or missing ones are left out.
    static func resolve(
        _ ends: [ThingLink.End], items: [Item], lists: [ItemList], entries: [ListEntry], habits: [Habit]
    ) -> [Thing] {
        ends.compactMap { end in
            switch end.kind {
            case .item:
                return items.first { $0.id == end.id && $0.deletedAt == nil }.map(Thing.item)
            case .list:
                return lists.first { $0.id == end.id && $0.deletedAt == nil }.map(Thing.list)
            case .entry:
                guard let entry = entries.first(where: { $0.id == end.id && $0.deletedAt == nil }) else { return nil }
                let list = lists.first { $0.id == entry.listId && $0.deletedAt == nil }
                guard list != nil else { return nil }
                return .entry(entry, list: list)
            case .habit:
                return habits.first { $0.id == end.id && $0.deletedAt == nil }.map(Thing.habit)
            }
        }
    }

    /// The order a Linked section shows them in: open to-dos by date (undated last),
    /// then lists and list things, then plans by date, then habits, then done or dropped ones.
    static func sorted(_ things: [Thing]) -> [Thing] {
        func rank(_ thing: Thing) -> Int {
            switch thing {
            case .item(let item):
                if item.status == .done || item.status == .dropped { return 5 }
                return item.kind == .plan ? 3 : 0
            case .list: return 1
            case .entry: return 2
            case .habit: return 4
            }
        }
        func date(_ thing: Thing) -> Date {
            if case .item(let item) = thing, item.timePrecision != .none, let start = item.startAt { return start }
            return .distantFuture
        }
        return things.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            if ra != rb { return ra < rb }
            let (da, db) = (date(a.element), date(b.element))
            if da != db { return da < db }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The plan (or to-do) this item is for: the item it was added to.
    static func parent(of itemId: String, links: [ThingLink], items: [Item]) -> Item? {
        let end = ThingLink.End.item(itemId)
        guard let link = links.first(where: { $0.isLive && $0.from == end && $0.toKind == .item }) else { return nil }
        return items.first { $0.id == link.toId && $0.deletedAt == nil }
    }

    /// The items added to this one (its to-dos), deleted ones left out.
    static func children(of itemId: String, links: [ThingLink], items: [Item]) -> [Item] {
        let end = ThingLink.End.item(itemId)
        let ids = Set(links.filter { $0.isLive && $0.to == end && $0.fromKind == .item }.map(\.fromId))
        return items.filter { ids.contains($0.id) && $0.deletedAt == nil }
    }

    // MARK: - Linking

    /// Which way a new link goes when `picked` is added from `screen`'s Linked section (or
    /// `screen` is linked to `picked` with Link to…). A to-do goes on a plan; a list, a
    /// list thing or a habit goes on a plan or to-do; otherwise what was picked goes on
    /// the screen it was picked from.
    static func direction(
        screen: ThingLink.End, picked: ThingLink.End, items: [Item]
    ) -> (from: ThingLink.End, to: ThingLink.End) {
        func kind(_ end: ThingLink.End) -> Item.Kind? {
            guard end.kind == .item else { return nil }
            return items.first { $0.id == end.id }?.kind
        }
        switch (screen.kind, picked.kind) {
        case (.item, .item):
            let (a, b) = (kind(screen), kind(picked))
            if a == .plan && b != .plan { return (picked, screen) }
            if b == .plan && a != .plan { return (screen, picked) }
            return (picked, screen)
        case (.item, _):
            return (picked, screen)
        case (_, .item):
            return (screen, picked)
        default:
            return (picked, screen)
        }
    }

    /// The live links a new one replaces: an item is for one item at most.
    static func replaced(byLinking from: ThingLink.End, to: ThingLink.End, in links: [ThingLink]) -> [ThingLink] {
        guard from.kind == .item, to.kind == .item else { return [] }
        return links.filter { $0.isLive && $0.from == from && $0.toKind == .item && $0.to != to }
    }

    /// Already linked either way.
    static func isLinked(_ a: ThingLink.End, _ b: ThingLink.End, in links: [ThingLink]) -> Bool {
        links.contains { $0.isLive && (($0.from == a && $0.to == b) || ($0.from == b && $0.to == a)) }
    }

    // MARK: - Dates

    /// It already happened: its day is before today (or it's done).
    static func isPast(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        if item.status == .done { return true }
        guard item.timePrecision != .none, let start = item.startAt else { return false }
        let last = item.timePrecision == .range ? (item.endAt ?? start) : start
        return calendar.startOfDay(for: last) < calendar.startOfDay(for: now)
    }

    /// A to-do dated on a later day than the plan it's for.
    static func landsAfter(_ child: Item, plan: Item, calendar: Calendar) -> Bool {
        guard child.timePrecision != .none, let day = child.startAt,
              plan.timePrecision != .none, let planDay = plan.startAt else { return false }
        return calendar.startOfDay(for: day) > calendar.startOfDay(for: planDay)
    }

    /// Open to-dos for this plan that now land after it (it moved earlier, or they slipped).
    static func openAfter(_ plan: Item, children: [Item], calendar: Calendar) -> [Item] {
        children.filter { isOpen($0) && landsAfter($0, plan: plan, calendar: calendar) }
    }

    /// The same to-do, moved to the day before the plan (keeping its time), or the plan's
    /// day when that's today or already past. Nil if the plan has no date.
    static func movedBefore(_ child: Item, plan: Item, now: Date, calendar: Calendar) -> Item? {
        guard plan.timePrecision != .none, let planDay = plan.startAt else { return nil }
        let today = calendar.startOfDay(for: now)
        let planStart = calendar.startOfDay(for: planDay)
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: planStart) ?? planStart
        let target = dayBefore >= today ? dayBefore : planStart
        var moved = child
        if child.timePrecision == .none || child.startAt == nil {
            moved.timePrecision = .day
            moved.startAt = target
            return moved
        }
        guard let start = child.startAt else { return nil }
        let time = calendar.dateComponents([.hour, .minute, .second], from: start)
        let newStart = calendar.date(
            bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: target) ?? target
        if let end = child.endAt {
            moved.endAt = newStart.addingTimeInterval(end.timeIntervalSince(start))
        }
        moved.startAt = newStart
        return moved
    }

    /// Open to-dos left on a plan that's done or dropped: "2 things didn't get done".
    static func leftOpen(_ plan: Item, children: [Item]) -> [Item] {
        guard plan.status == .done || plan.status == .dropped else { return [] }
        return children.filter(isOpen)
    }

    static func isOpen(_ item: Item) -> Bool { item.status == .open || item.status == .waiting }

    // MARK: - Words

    /// "To-do · Wed, Jan 21", "Plan · Sat, Jan 24", "List · 8 things", "Habit · 3× a week".
    static func detail(_ thing: Thing, entries: [ListEntry], now: Date, calendar: Calendar) -> String {
        switch thing {
        case .item(let item):
            var parts = [item.kind == .plan ? "Plan" : "To-do"]
            if item.timePrecision != .none, let start = item.startAt {
                parts.append(start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
            }
            switch item.status {
            case .done: parts.append("done")
            case .dropped: parts.append("dropped")
            default: if isPast(item, now: now, calendar: calendar) { parts.append("already happened") }
            }
            return parts.joined(separator: " · ")
        case .list(let list):
            let count = entries.filter { $0.listId == list.id && !$0.isDone && $0.deletedAt == nil }.count
            return "List · " + (count == 1 ? "1 thing" : "\(count) things")
        case .entry(_, let list):
            return "From \(list?.name ?? "a list")"
        case .habit(let habit):
            return "Habit · \(habit.rhythm)"
        }
    }

    /// Matches the search box: every word appears in the title (any case, any accents).
    static func matches(_ text: String, query: String) -> Bool {
        let words = query.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return true }
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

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
