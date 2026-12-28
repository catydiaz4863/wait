import Foundation

/// One line of the bell's history (the server's activity.ts): what a friend did, or a step
/// of my own ("🏆 You joined Gym"). Kept 30 days.
struct ActivityItem: Decodable, Identifiable, Equatable {
    struct From: Decodable, Equatable {
        let id: String
        let name: String
    }

    let id: String
    /// When, as the server wrote it ("2026-12-28T03:00:00.000Z").
    let at: String
    let title: String
    let body: String
    var groupId: String?
    var planId: String?
    /// A to-do a friend sent: its id on my phone.
    var askId: String?
    var from: From?
    var mine: Bool

    var date: Date { ActivityHistory.date(at) ?? .distantPast }
}

/// Sorting, filtering and opening the history. Only the "seen up to" time is kept, on this phone.
enum ActivityHistory {
    /// The chips on top.
    enum Filter: String, CaseIterable, Identifiable {
        case all, challenges, plans, friends, lists
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: "All"
            case .challenges: "🏆 Challenges"
            case .plans: "📅 Plans"
            case .friends: "👥 Friends"
            case .lists: "📋 Lists"
            }
        }
    }

    /// What tapping a line opens.
    enum Link: Equatable {
        case challenge(String)
        case plan(String)
        case list(String)
        /// A shared event, or a to-do a friend sent: its item id.
        case item(String)
    }

    enum Section: Int, CaseIterable, Identifiable {
        case today, thisWeek, earlier
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .today: "Today"
            case .thisWeek: "This week"
            case .earlier: "Earlier"
            }
        }
    }

    static func date(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// What it opens, if that's still on this phone (a list I left has nothing to open).
    static func link(_ item: ActivityItem, listIds: Set<String>, itemIds: Set<String>) -> Link? {
        if let plan = item.planId { return .plan(plan) }
        // A to-do I haven't said yes to isn't on my phone: it waits on top instead.
        if let ask = item.askId { return itemIds.contains(ask) ? .item(ask) : nil }
        guard let group = item.groupId else { return nil }
        if group.hasPrefix("challenge:") { return .challenge(String(group.dropFirst("challenge:".count))) }
        if listIds.contains(group) { return .list(group) }
        if itemIds.contains(group) { return .item(group) }
        return nil
    }

    /// Which chip it's under. With nothing to open, it's about a friend (a request, a nudge).
    static func filter(_ item: ActivityItem) -> Filter {
        if item.planId != nil { return .plans }
        if item.askId != nil { return .friends }
        if item.groupId?.hasPrefix("challenge:") == true { return .challenges }
        return item.groupId == nil ? .friends : .plans
    }

    /// The same, for what's waiting on me.
    static func filter(_ entry: InboxEntry) -> Filter {
        switch entry.kind {
        case .request, .ask, .see: .friends
        case .invite(let share): share.kind == .list ? .lists : .plans
        case .challenge: .challenges
        }
    }

    /// Shared list or event? Only this phone knows which a group is.
    static func filter(_ item: ActivityItem, listIds: Set<String>) -> Filter {
        if let group = item.groupId, listIds.contains(group) { return .lists }
        return filter(item)
    }

    static func shows(_ filter: Filter, _ item: ActivityItem, listIds: Set<String>) -> Bool {
        filter == .all || Self.filter(item, listIds: listIds) == filter
    }

    static func shows(_ filter: Filter, _ entry: InboxEntry) -> Bool {
        filter == .all || Self.filter(entry) == filter
    }

    static func section(_ date: Date, now: Date, calendar: Calendar) -> Section {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return days < 7 ? .thisWeek : .earlier
    }

    struct Group: Identifiable, Equatable {
        let section: Section
        let rows: [ActivityItem]
        var id: Int { section.rawValue }
    }

    /// Today, This week, Earlier: newest first in each, empty ones left out.
    static func sections(_ items: [ActivityItem], now: Date, calendar: Calendar) -> [Group] {
        let sorted = items.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id < $1.id }
        return Section.allCases.compactMap { section in
            let rows = sorted.filter { Self.section($0.date, now: now, calendar: calendar) == section }
            return rows.isEmpty ? nil : Group(section: section, rows: rows)
        }
    }

    // MARK: - Seen (the faint dot)

    static let seenKey = "activitySeenAt"

    static func seenAt(_ defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: seenKey) as? Date
    }

    /// New since I last closed the bell. The very first time nothing is, so updating
    /// the app doesn't dot a month of history. My own steps never are.
    static func isNew(_ item: ActivityItem, seenAt: Date?) -> Bool {
        guard !item.mine, let seenAt else { return false }
        return item.date > seenAt
    }

    static func markSeen(_ now: Date = Date(), _ defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: seenKey)
    }
}
