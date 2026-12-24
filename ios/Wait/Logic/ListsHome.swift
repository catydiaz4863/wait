import Foundation

/// How the Lists tab is laid out (48.1, 48.15): 📌 Pinned on top, then 👥 Shared and
/// 🙂 My lists in the order I pick, each sorted my way and showing 5 before "＋ more".
struct ListsHome: Equatable {
    enum Sort: String, CaseIterable, Identifiable {
        case mostUsed, recent, newest, az, mine
        var id: String { rawValue }

        var title: String {
            switch self {
            case .mostUsed: return "Most used"
            case .recent: return "Recently opened"
            case .newest: return "Newest"
            case .az: return "A to Z"
            case .mine: return "My order"
            }
        }

        var blurb: String? {
            switch self {
            case .mostUsed: return "The ones you open and change the most"
            case .mine: return "Drag them where you want"
            default: return nil
            }
        }
    }

    enum First: String, CaseIterable {
        case shared, mine
    }

    enum Kind: String, CaseIterable {
        case pinned, shared, mine

        var title: String {
            switch self {
            case .pinned: return "📌 Pinned"
            case .shared: return "👥 Shared"
            case .mine: return "🙂 My lists"
            }
        }
    }

    struct Section: Equatable, Identifiable {
        let kind: Kind
        let lists: [ItemList]
        var id: Kind { kind }
    }

    /// Each section shows this many, then "＋ N more" (48.1). Pinned shows all: I picked them.
    static let cap = 5
    /// Uses older than this don't count for "Most used".
    static let useWindow: TimeInterval = 60 * 86_400

    let sections: [Section]

    /// - use: when I opened or changed each list (ListUse), newest last.
    /// - order: "My order", list ids top to bottom; lists not in it go after, newest first.
    static func build(_ lists: [ItemList], isShared: (String) -> Bool, sort: Sort, first: First,
                      use: [String: [Date]], order: [String], now: Date) -> ListsHome {
        let live = lists.filter { $0.deletedAt == nil }
        let pinned = live.filter { $0.pinnedAt != nil }.sorted { ($0.pinnedAt!, $0.id) < ($1.pinnedAt!, $1.id) }
        let rest = sorted(live.filter { $0.pinnedAt == nil }, by: sort, use: use, order: order, now: now)
        let shared = rest.filter { isShared($0.id) }
        let mine = rest.filter { !isShared($0.id) }
        let middle: [Section] = [Section(kind: .shared, lists: shared), Section(kind: .mine, lists: mine)]
        return ListsHome(sections: [Section(kind: .pinned, lists: pinned)]
            + (first == .shared ? middle : middle.reversed()))
    }

    static func sorted(_ lists: [ItemList], by sort: Sort, use: [String: [Date]], order: [String],
                       now: Date) -> [ItemList] {
        let newest: (ItemList, ItemList) -> Bool = { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        switch sort {
        case .newest:
            return lists.sorted(by: newest)
        case .az:
            return lists.sorted {
                let order = $0.name.localizedCaseInsensitiveCompare($1.name)
                return order == .orderedSame ? newest($0, $1) : order == .orderedAscending
            }
        case .recent:
            let last = { (list: ItemList) in use[list.id]?.max() ?? .distantPast }
            return lists.sorted { last($0) == last($1) ? newest($0, $1) : last($0) > last($1) }
        case .mostUsed:
            let since = now.addingTimeInterval(-useWindow)
            let count = { (list: ItemList) in use[list.id]?.filter { $0 >= since }.count ?? 0 }
            let last = { (list: ItemList) in use[list.id]?.max() ?? .distantPast }
            return lists.sorted {
                if count($0) != count($1) { return count($0) > count($1) }
                if last($0) != last($1) { return last($0) > last($1) }
                return newest($0, $1)
            }
        case .mine:
            let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            return lists.sorted {
                switch (place[$0.id], place[$1.id]) {
                case let (a?, b?): return a < b
                case (nil, nil): return newest($0, $1)
                case (_?, nil): return false  // new ones show up top, where I'll see them
                case (nil, _?): return true
                }
            }
        }
    }

    /// What a section shows: the first 5 unless I opened it up, and how many are hidden.
    static func visible(_ lists: [ItemList], kind: Kind, expanded: Bool) -> (shown: [ItemList], hidden: Int) {
        guard kind != .pinned, !expanded, lists.count > cap else { return (lists, 0) }
        return (Array(lists.prefix(cap)), lists.count - cap)
    }

    /// "4 want to", "3 left", "All done ✓", "Empty".
    static func subtitle(_ list: ItemList, open: Int, done: Int) -> String {
        if open == 0 && done == 0 { return "Empty" }
        // 📸 A diary (65) has nothing to check off: just how many so far.
        if list.isDiary { return "\(open + done) so far" }
        if list.keepsDone {
            if open == 0 { return done == 1 ? "1 done" : "\(done) done" }
            return done == 0 ? "\(open) want to" : "\(done) done · \(open) want to"
        }
        if open == 0 { return "All done ✓" }
        return "\(open) left"
    }

    /// "Made Mar 3 · updated today" (48.16).
    static func stamp(made: Date, updated: Date, now: Date, calendar: Calendar) -> String {
        "Made \(day(made, now: now, calendar: calendar)) · updated \(day(updated, now: now, calendar: calendar))"
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "yesterday" }
        var style = Date.FormatStyle().month(.abbreviated).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date.formatted(style)
    }
}

/// When I open or change a list, kept on this phone only, for "Most used" and
/// "Recently opened" (48.15). Just times, the last 30 per list.
enum ListUse {
    static let key = "listUse"
    static let keep = 30

    static func all(_ defaults: UserDefaults = .standard) -> [String: [Date]] {
        let raw = defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        return raw.mapValues { $0.map(Date.init(timeIntervalSince1970:)) }
    }

    static func record(_ listId: String, now: Date = Date(), _ defaults: UserDefaults = .standard) {
        var raw = defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        raw[listId] = Array(((raw[listId] ?? []) + [now.timeIntervalSince1970]).suffix(keep))
        defaults.set(raw, forKey: key)
    }

    static func forget(_ listId: String, _ defaults: UserDefaults = .standard) {
        var raw = defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        raw[listId] = nil
        defaults.set(raw, forKey: key)
    }
}

/// Search all lists (48.13): names, notes and places on every list, To-dos too.
enum ListSearch {
    struct Group: Equatable, Identifiable {
        let list: ItemList
        let entries: [ListEntry]
        var id: String { list.id }
    }

    static func matches(_ text: String?, _ query: String) -> Bool {
        guard let text else { return false }
        return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Lists whose name matches show with nothing under them unless things on them match too.
    static func groups(_ query: String, lists: [ItemList], entries: [ListEntry]) -> [Group] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let live = lists.filter { $0.deletedAt == nil }
        let found = Dictionary(grouping: entries.filter { entry in
            entry.deletedAt == nil && (matches(entry.text, q) || matches(entry.note, q)
                || matches(entry.store, q) || matches(entry.place?.name, q))
        }, by: \.listId)
        return live.compactMap { list in
            let hits = (found[list.id] ?? []).sorted { ($0.isDone ? 0 : 1, $0.createdAt) > ($1.isDone ? 0 : 1, $1.createdAt) }
            guard !hits.isEmpty || matches(list.name, q) else { return nil }
            return Group(list: list, entries: hits)
        }
        .sorted { ($0.entries.count, $0.list.name) > ($1.entries.count, $1.list.name) }
    }

    /// To-dos whose title matches, open first.
    static func todos(_ query: String, items: [Item]) -> [Item] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return items.filter { TodoGroups.isTodo($0) && $0.deletedAt == nil && matches($0.title, q) }
            .sorted { ($0.status == .open ? 1 : 0, $0.createdAt) > ($1.status == .open ? 1 : 0, $1.createdAt) }
    }
}
