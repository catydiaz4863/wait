import Foundation

/// "✨ What should I do?": only when I ask. Pick a mood, get ideas from my own stuff
/// (lists, to-dos, habits), each at a time that fits the next free stretch today.
/// Pure logic, unit-tested.
enum Ideas {
    /// Test mode's pretend free time.
    static let testMinutes = 3 * 60
    /// Busy day: this many to-dos for today (or overdue). The sheet offers to talk it through.
    static let busyCount = HomeFocus.busyDay
    /// Ideas shown per mood.
    static let perMood = 3
    /// "One that matters": a must-do due within this many days.
    static let mattersDays = 7

    enum Mood: String, CaseIterable, Identifiable {
        case social, chores, meTime
        /// School or work, done early. Only when School or Work is on my plate.
        case getAhead
        var id: String { rawValue }
        var label: String {
            switch self {
            case .social: "🥂 Social"
            case .chores: "🧹 Chores"
            case .meTime: "💆 Me time"
            case .getAhead: "📚 Get ahead"
            }
        }
    }

    /// What tapping an idea does.
    enum Action: Equatable {
        /// A new to-do at the suggested time.
        case add(title: String)
        /// One of my to-dos, put at the suggested time today.
        case move(Item)
        /// A work session for this deadline ("Work on: Lab report").
        case session(for: Item)
    }

    struct Idea: Identifiable, Equatable {
        let id: String
        let text: String
        /// Where it came from: "Groceries · eggs, milk +2".
        let detail: String?
        let minutes: Int
        let at: Date
        let action: Action
    }

    /// A free stretch of time today.
    struct Stretch: Equatable {
        let start: Date
        let end: Date
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    // MARK: - Busy or light

    /// To-dos for today, plus overdue ones I haven't let go. Not undated ones or next week's:
    /// they don't make today busy.
    static func todayLoad(_ items: [Item], now: Date, calendar: Calendar) -> Int {
        items.filter { item in
            guard item.status == .open, item.deletedAt == nil,
                  item.kind == .task || item.kind == .money else { return false }
            if Missed.isLetGo(item, now: now, calendar: calendar) { return false }
            if HomeFocus.isOverdue(item, now: now, calendar: calendar) { return true }
            if let due = item.dueAt, calendar.isDate(due, inSameDayAs: now) { return true }
            guard item.timePrecision != .none, let start = item.startAt else { return false }
            return calendar.isDate(start, inSameDayAs: now)
        }.count
    }

    static func isBusy(_ items: [Item], now: Date, calendar: Calendar) -> Bool {
        todayLoad(items, now: now, calendar: calendar) >= busyCount
    }

    /// A free day: not swamped, and 3+ free hours in a row left. Then Home shows the
    /// free-day card (and the ✨, if it's set to free days).
    static let freeDayMinutes = 3 * 60
    static func isFreeDay(
        _ items: [Item], busy extra: [Item] = [], hours: Slotting.Window, now: Date, calendar: Calendar
    ) -> Bool {
        freeDayStretch(items, busy: extra, hours: hours, now: now, calendar: calendar) != nil
    }

    /// The day's biggest free stretch, on a free day: where the free-day card's ideas go.
    static func freeDayStretch(
        _ items: [Item], busy extra: [Item] = [], hours: Slotting.Window, now: Date, calendar: Calendar
    ) -> Stretch? {
        guard !isBusy(items, now: now, calendar: calendar),
              let best = stretches(items, busy: extra, hours: hours, now: now, calendar: calendar)
                .max(by: { $0.minutes < $1.minutes }),
              best.minutes >= freeDayMinutes else { return nil }
        return best
    }

    /// Where "✨ What should I do?" shows on Home. Settings → How you plan.
    enum ShowMode: String, CaseIterable, Identifiable {
        case everyDay, freeDays, off
        var id: String { rawValue }
        var label: String {
            switch self {
            case .everyDay: "Every day"
            case .freeDays: "Only on free days"
            case .off: "Off"
            }
        }
    }

    static let showKey = "ideasShow"

    /// Saved choice; before there was one, the old on/off switch (on = free days).
    static func showMode(_ defaults: UserDefaults = .standard) -> ShowMode {
        if let raw = defaults.string(forKey: showKey), let mode = ShowMode(rawValue: raw) { return mode }
        return (defaults.object(forKey: enabledKey) as? Bool ?? true) ? .freeDays : .off
    }

    /// The small ✨ in the chip row.
    static func showsButton(_ mode: ShowMode, freeDay: Bool) -> Bool {
        mode == .everyDay || (mode == .freeDays && freeDay)
    }

    /// The free-day card with moods: on a free day, unless off or hidden today.
    static func showsCard(_ mode: ShowMode, freeDay: Bool, hiddenToday: Bool) -> Bool {
        mode != .off && freeDay && !hiddenToday
    }

    /// "✨ What should I do?": the soonest free stretch left today that's long enough to
    /// do something (any day, busy or not). Nil: no room left today.
    static let nowMinutes = 30
    static func nextStretch(
        _ items: [Item], busy extra: [Item] = [], hours: Slotting.Window, now: Date, calendar: Calendar
    ) -> Stretch? {
        stretches(items, busy: extra, hours: hours, now: now, calendar: calendar)
            .first { $0.minutes >= nowMinutes }
    }

    /// Every free stretch left today inside my hours, in order.
    static func stretches(
        _ items: [Item], busy extra: [Item] = [], hours: Slotting.Window, now: Date, calendar: Calendar
    ) -> [Stretch] {
        let day = calendar.startOfDay(for: now)
        guard let open = calendar.date(byAdding: .minute, value: hours.start, to: day),
              let close = calendar.date(byAdding: .minute, value: hours.end, to: day) else { return [] }
        var cursor = max(open, Slotting.roundedUp(now, calendar: calendar))
        guard cursor < close else { return [] }
        let taken = Slotting.busyTimes(items + extra, calendar: calendar)
            .filter { $0.end > cursor && $0.start < close }
            .sorted { $0.start < $1.start }
        var out: [Stretch] = []
        func consider(_ end: Date) {
            guard end > cursor else { return }
            out.append(Stretch(start: cursor, end: end))
        }
        for block in taken {
            consider(min(block.start, close))
            cursor = max(cursor, block.end)
        }
        consider(close)
        return out
    }

    /// "Free afternoon", "Free evening", "Free day".
    static func title(_ stretch: Stretch, calendar: Calendar) -> String {
        let startHour = calendar.component(.hour, from: stretch.start)
        if stretch.minutes >= 8 * 60 { return "Free day" }
        switch startHour {
        case ..<12: return "Free morning"
        case 12..<17: return "Free afternoon"
        default: return "Free evening"
        }
    }

    // MARK: - One that matters

    /// A must-do due soon that isn't on today's schedule yet: worth doing in the free time.
    static func oneThatMatters(_ items: [Item], skipping: Set<String> = [], now: Date, calendar: Calendar) -> Item? {
        let limit = calendar.date(byAdding: .day, value: mattersDays + 1, to: calendar.startOfDay(for: now)) ?? now
        return items
            .filter { item in
                guard item.kind == .task, item.status == .open, item.deletedAt == nil,
                      item.importance == .must, !skipping.contains(item.id),
                      let due = item.dueAt, due > now, due < limit else { return false }
                // Already has a time today: it's in Today.
                if item.timePrecision == .exact, let start = item.startAt, calendar.isDate(start, inSameDayAs: now) {
                    return false
                }
                return true
            }
            .min { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
    }

    /// "⭐ Something that matters", one at a time: the best important thing that fits now,
    /// then must-dos due this week. `shown` is what "Another one" already passed on: only
    /// for this time the sheet is open, nothing is saved.
    static func matters(
        _ items: [Item], shown: Set<String>, now: Date, hours: Slotting.Window, calendar: Calendar
    ) -> PickThree.Pick? {
        if let pick = HomeFocus.doThisNow(items, skipping: shown, now: now, hours: hours, calendar: calendar) {
            return pick
        }
        guard let item = oneThatMatters(items, skipping: shown, now: now, calendar: calendar) else { return nil }
        return PickThree.Pick(item: item, minutes: PickThree.estimate(item), reason: "Coming up")
    }

    // MARK: - Ideas

    /// What the ideas are made from. Friends and shared ids come from the app.
    struct Sources {
        var items: [Item]
        var lists: [ItemList] = []
        var entries: [ListEntry] = []
        var habits: [Habit] = []
        /// Habits I haven't hit this week yet.
        var habitsToDo: Set<String> = []
        var friends: [String] = []
        /// Friends who share their free time and are free during the stretch too.
        var freeToo: [FreeToo] = []
        /// Items shared with friends: not mine alone to move.
        var shared: Set<String> = []
        /// Already up top as "One that matters": not again in Get ahead.
        var featured: String?
    }

    /// A friend who's free when I am: their name and the time we overlap.
    struct FreeToo: Equatable {
        let name: String
        let block: FreeTime.Block
    }

    /// Up to 3 ideas for the mood, each at the first time that fits in the stretch.
    static func ideas(
        for mood: Mood, from sources: Sources, in stretch: Stretch, busy extra: [Item] = [],
        now: Date, calendar: Calendar
    ) -> [Idea] {
        let busy = Slotting.busyTimes(sources.items + extra, calendar: calendar)
        let window = window(of: stretch, calendar: calendar)
        let planned = plannedText(sources.items, now: now, calendar: calendar)

        func idea(_ id: String, _ text: String, _ detail: String?, minutes: Int, _ action: Action) -> Idea? {
            let length = min(minutes, stretch.minutes)
            guard let at = Slotting.firstFree(on: stretch.start, window: window, minutes: length, busy: busy,
                                              now: now, calendar: calendar) else { return nil }
            return Idea(id: id, text: text, detail: detail, minutes: length, at: at, action: action)
        }

        var out: [Idea] = []
        switch mood {
        case .chores:
            // Errands from my shopping lists that no plan covers yet.
            for list in sources.lists where list.kind == .shopping && list.deletedAt == nil {
                let open = openEntries(list, sources.entries)
                guard !open.isEmpty, !planned.contains(where: { PlanLinks.mentionsList(list, in: $0) }) else { continue }
                let text = list.name.lowercased().contains("grocer") ? "Go grocery shopping" : "Shopping: \(list.name)"
                if let found = idea("list-\(list.id)", text, "\(list.name) · \(PlanLinks.summary(open))",
                                    minutes: 60, .add(title: text)) {
                    out.append(found)
                }
            }
            // Flexible to-dos for later this week, then undated ones: do them now.
            let movable = movableTodos(sources, now: now, calendar: calendar)
            for item in movable {
                let detail = item.startAt.map { "Moves from " + dayName($0, now: now, calendar: calendar) }
                    ?? "On your to-do list"
                if let found = idea("item-\(item.id)", item.title, detail,
                                    minutes: PickThree.estimate(item), .move(item)) {
                    out.append(found)
                }
            }
        case .social:
            // Friends free when I am come first: the best kind of idea.
            for free in sources.freeToo where !planned.contains(where: { PlanLinks.mentions(free.name, in: $0) }) {
                let text = "Hang out with \(free.name)"
                out.append(Idea(id: "free-\(free.name)", text: text,
                                detail: "Free \(FreeTime.range(free.block, calendar: calendar)) too",
                                minutes: min(free.block.minutes, 120), at: free.block.start, action: .add(title: text)))
            }
            for list in sources.lists where list.kind == .places && list.deletedAt == nil {
                for entry in openEntries(list, sources.entries).sorted(by: { $0.createdAt > $1.createdAt })
                where !planned.contains(where: { PlanLinks.mentions(entry.text, in: $0) }) {
                    let text = "Try \(entry.text)"
                    if let found = idea("entry-\(entry.id)", text, list.name, minutes: 90, .add(title: text)) {
                        out.append(found)
                    }
                }
            }
            for name in sources.friends where !planned.contains(where: { PlanLinks.mentions(name, in: $0) })
                && !sources.freeToo.contains(where: { $0.name == name }) {
                let text = "Text \(name) to hang out"
                if let found = idea("friend-\(name)", text, nil, minutes: 15, .add(title: text)) {
                    out.append(found)
                }
            }
        case .getAhead:
            out = getAheadIdeas(sources, now: now, calendar: calendar).compactMap { pick in
                idea(pick.id, pick.text, pick.detail, minutes: pick.minutes, pick.action)
            }
        case .meTime:
            for habit in sources.habits where habit.deletedAt == nil && sources.habitsToDo.contains(habit.id) {
                if let days = habit.usualDays, !days.isEmpty,
                   !days.contains(calendar.component(.weekday, from: now)) { continue }
                guard !planned.contains(where: { PlanLinks.mentions(habit.name, in: $0) }) else { continue }
                let minutes = habit.hasUsualTime
                    ? max(((habit.usualEnd ?? 0) - (habit.usualStart ?? 0) + 24 * 60) % (24 * 60), 30) : 60
                let text = "\(habit.emoji) \(habit.name)"
                if let found = idea("habit-\(habit.id)", text, habit.rhythm, minutes: minutes, .add(title: habit.name)) {
                    out.append(found)
                }
            }
            for list in sources.lists where list.kind == .ideas && list.deletedAt == nil {
                let verb = verb(for: list)
                for entry in openEntries(list, sources.entries).sorted(by: { $0.createdAt > $1.createdAt })
                where !planned.contains(where: { PlanLinks.mentions(entry.text, in: $0) }) {
                    let text = verb.map { "\($0) \(entry.text)" } ?? entry.text
                    if let found = idea("entry-\(entry.id)", text, list.name,
                                        minutes: verb == "Watch" ? 120 : 60, .add(title: text)) {
                        out.append(found)
                    }
                }
            }
            if out.isEmpty, let rest = idea("rest", "😌 An hour just for you", "Nap, walk, a show: your call",
                                            minutes: 60, .add(title: "Me time")) {
                out.append(rest)
            }
        }
        return Array(out.prefix(perMood))
    }

    // MARK: - Pieces

    /// The stretch as minutes after midnight, for Slotting.
    static func window(of stretch: Stretch, calendar: Calendar) -> Slotting.Window {
        let day = calendar.startOfDay(for: stretch.start)
        let start = Int(stretch.start.timeIntervalSince(day) / 60)
        return Slotting.Window(start: start, end: start + stretch.minutes)
    }

    /// Titles (and notes) of what I already have coming up or on my list, so an idea
    /// that's already planned ("Avengers" with Angel on Friday) isn't suggested again.
    static func plannedText(_ items: [Item], now: Date, calendar: Calendar) -> [String] {
        let today = calendar.startOfDay(for: now)
        return items.compactMap { item in
            guard item.deletedAt == nil, item.status == .open || item.status == .waiting else { return nil }
            if let start = item.startAt, start < today, item.timePrecision != .none { return nil }
            return [item.title, item.note].compactMap { $0 }.joined(separator: " ")
        }
    }

    static func openEntries(_ list: ItemList, _ entries: [ListEntry]) -> [ListEntry] {
        entries.filter { $0.listId == list.id && !$0.isDone && $0.deletedAt == nil && $0.lovedAt == nil }
    }

    /// My own flexible to-dos I could do today instead: later this week first, then undated.
    /// Not set times, not shared ones or ones with people, not work or school, not repeats.
    static func movableTodos(_ sources: Sources, now: Date, calendar: Calendar) -> [Item] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let weekOut = calendar.date(byAdding: .day, value: PickThree.upcomingDays + 1, to: calendar.startOfDay(for: now)) ?? now
        let mine = sources.items.filter { item in
            item.kind == .task && item.status == .open && item.deletedAt == nil
                && item.firmness != .locked && item.repeatRule == nil && item.seriesId == nil
                && item.sessionFor == nil && item.dueAt == nil
                && (item.people ?? []).isEmpty && !sources.shared.contains(item.id)
                && (item.area == nil || item.area == .personal)
        }
        let later = mine.filter { item in
            guard item.timePrecision != .none, let start = item.startAt else { return false }
            return start >= tomorrow && start < weekOut
        }.sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
        let undated = mine.filter { $0.timePrecision == .none }
            .sorted { a, b in
                if a.importance != b.importance { return a.importance == .must }
                return a.createdAt < b.createdAt
            }
        return later + undated
    }

    /// School and work, early: sessions booked for later this week, then deadlines in the
    /// next two weeks with nothing booked today, then undated school/work to-dos.
    static func getAheadIdeas(
        _ sources: Sources, now: Date, calendar: Calendar
    ) -> [(id: String, text: String, detail: String?, minutes: Int, action: Action)] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let weekOut = calendar.date(byAdding: .day, value: PickThree.upcomingDays + 1, to: today) ?? now
        let twoWeeks = calendar.date(byAdding: .day, value: Deadlines.maxDaysBefore + 1, to: today) ?? now
        let open = sources.items.filter { item in
            item.kind == .task && item.status == .open && item.deletedAt == nil
                && (item.area == .school || item.area == .work)
                && item.firmness != .locked && item.repeatRule == nil && item.seriesId == nil
                && (item.people ?? []).isEmpty && !sources.shared.contains(item.id)
        }
        func due(_ id: String?) -> String? {
            guard let id, let deadline = sources.items.first(where: { $0.id == id }), let at = deadline.dueAt else { return nil }
            return Deadlines.label(at, now: now, calendar: calendar)
        }
        var out: [(id: String, text: String, detail: String?, minutes: Int, action: Action)] = []
        // Work sessions on a later day this week: do one now.
        let sessions = open.filter { item in
            guard item.sessionFor != nil, item.timePrecision != .none, let start = item.startAt else { return false }
            return start >= tomorrow && start < weekOut
        }.sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
        var covered = Set<String>()
        for session in sessions {
            guard let deadline = session.sessionFor, covered.insert(deadline).inserted else { continue }
            let moves = session.startAt.map { "Moves from " + dayName($0, now: now, calendar: calendar) }
            out.append(("item-\(session.id)", session.title,
                        [moves, due(deadline)].compactMap { $0 }.joined(separator: " · "),
                        PickThree.estimate(session), .move(session)))
        }
        // Deadlines coming up with no session today: start one.
        let bookedToday = Set(open.compactMap { item -> String? in
            guard let start = item.startAt, calendar.isDate(start, inSameDayAs: now) else { return nil }
            return item.sessionFor
        })
        let deadlines = open.filter { item in
            guard item.sessionFor == nil, let at = item.dueAt else { return false }
            return at > now && at < twoWeeks && !bookedToday.contains(item.id) && !covered.contains(item.id)
                && item.id != sources.featured
        }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        for deadline in deadlines {
            out.append(("due-\(deadline.id)", Deadlines.sessionTitle(for: deadline), due(deadline.id),
                        Deadlines.defaultMinutes, .session(for: deadline)))
        }
        // School or work to-dos with no day.
        for item in open where item.sessionFor == nil && item.dueAt == nil && item.timePrecision == .none {
            out.append(("item-\(item.id)", item.title, item.area?.title, PickThree.estimate(item), .move(item)))
        }
        return out
    }

    /// "Watch" for movies and shows, "Read" for books.
    static func verb(for list: ItemList) -> String? {
        let name = list.name.lowercased()
        if ["watch", "movie", "show", "film", "series"].contains(where: name.contains) { return "Watch" }
        if ["read", "book"].contains(where: name.contains) { return "Read" }
        return nil
    }

    static func dayName(_ date: Date, now: Date, calendar: Calendar) -> String {
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    /// The to-do the idea makes, or the moved one, at its time.
    static func apply(_ idea: Idea) -> Item {
        var item: Item
        switch idea.action {
        case .add(let title):
            item = Item(title: title)
        case .session(let deadline):
            item = Item(title: Deadlines.sessionTitle(for: deadline))
            item.sessionFor = deadline.id
            item.area = deadline.area
        case .move(let original):
            item = original
            item.resurfaceCount = 0
            item.nextCheckAt = nil
        }
        item.timePrecision = .exact
        item.startAt = idea.at
        item.endAt = idea.at.addingTimeInterval(TimeInterval(idea.minutes * 60))
        item.partOfDay = nil
        return item
    }

    // MARK: - Learning my mood

    static let countsKey = "ideasMoodCounts"
    static let hiddenKey = "ideasHiddenDay"
    static let enabledKey = "ideasOn"
    /// Moods I turned off in Settings (comma-separated raw values).
    static let offMoodsKey = "ideasOffMoods"
    /// Old keys from the light-day card: only cleared now.
    static let notNowKey = "ideasNotNow"
    static let nudgedKey = "ideasNudged"
    /// Test mode: pretend there's free time even when the day is full.
    static let alwaysKey = "ideasAlways"

    /// Moods in the order I usually pick them (ties keep Social, Chores, Me time, Get ahead).
    /// Get ahead only when School or Work is on my plate; never the ones I turned off.
    static func order(_ counts: [String: Int], getAhead: Bool = false, off: Set<Mood> = []) -> [Mood] {
        Mood.allCases.filter { (getAhead || $0 != .getAhead) && !off.contains($0) }.enumerated()
            .sorted { a, b in
                let ca = counts[a.element.rawValue] ?? 0, cb = counts[b.element.rawValue] ?? 0
                return ca != cb ? ca > cb : a.offset < b.offset
            }
            .map(\.element)
    }

    static func counts(_ defaults: UserDefaults = .standard) -> [String: Int] {
        defaults.dictionary(forKey: countsKey) as? [String: Int] ?? [:]
    }

    static func picked(_ mood: Mood, _ defaults: UserDefaults = .standard) {
        var all = counts(defaults)
        all[mood.rawValue, default: 0] += 1
        defaults.set(all, forKey: countsKey)
    }

    /// The mood I pick most, once I've picked one at least 3 times. "You usually pick 🥂 Social".
    static func usual(_ counts: [String: Int]) -> Mood? {
        guard let top = order(counts, getAhead: true).first, (counts[top.rawValue] ?? 0) >= 3 else { return nil }
        return top
    }

    static func offMoods(_ raw: String) -> Set<Mood> {
        Set(raw.split(separator: ",").compactMap { Mood(rawValue: String($0)) })
    }

    static func raw(_ moods: Set<Mood>) -> String {
        Mood.allCases.filter(moods.contains).map(\.rawValue).joined(separator: ",")
    }

    /// When there's no free time but test mode asks for some: the next 3 hours.
    static func testStretch(now: Date, calendar: Calendar) -> Stretch {
        let start = Slotting.roundedUp(now, calendar: calendar)
        return Stretch(start: start, end: start.addingTimeInterval(TimeInterval(testMinutes * 60)))
    }
}
