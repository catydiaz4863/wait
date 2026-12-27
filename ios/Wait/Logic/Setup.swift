import Foundation

/// The four one-tap questions after signing in, and what each answer changes. Kept on
/// this phone (UserDefaults); changeable any time in Profile → About you.
/// Pure logic apart from reading and saving, unit-tested.
struct SetupAnswers: Equatable, Codable {
    /// How you plan.
    enum Planning: String, Codable, CaseIterable, Identifiable {
        case byTheHour, inBetween, messy
        var id: String { rawValue }

        var label: String {
            switch self {
            case .byTheHour: "🗓 By the hour"
            case .inBetween: "⚖️ In between"
            case .messy: "🌊 Messy"
            }
        }

        /// "In between", for a settings row.
        var shortLabel: String {
            switch self {
            case .byTheHour: "By the hour"
            case .inBetween: "In between"
            case .messy: "Messy"
            }
        }

        var detail: String {
            switch self {
            case .byTheHour: "Exact times, more reminders"
            case .inBetween: "Some times, some vibes"
            case .messy: "Loose times, fewer pings"
            }
        }

        /// Told to the chat (as something wait. knows about you), so it plans your way.
        var memory: String {
            switch self {
            case .byTheHour: "Plans by the hour: likes exact times and reminders."
            case .inBetween: "Plans somewhere in between: exact times for real plans, loose for the rest."
            case .messy: "Plans loosely: prefers rough times (\"afternoon\") over exact ones, and few reminders."
            }
        }
    }

    /// What's on your plate. Life is always there; school or work turns on Areas.
    enum Plate: String, Codable, CaseIterable, Identifiable {
        case life, school, work
        var id: String { rawValue }

        var label: String {
            switch self {
            case .life: "🏠 Life"
            case .school: "🎓 School"
            case .work: "💼 Work"
            }
        }
    }

    /// Lists to start with.
    enum Starter: String, Codable, CaseIterable, Identifiable {
        case groceries, gifts, watch, restaurants, trips, books
        var id: String { rawValue }

        var label: String {
            switch self {
            case .groceries: "🛒 Groceries"
            case .gifts: "🎁 Gift ideas"
            case .watch: "🎬 Movies & shows"
            case .restaurants: "🍜 Restaurants to try"
            case .trips: "✈️ Trips & packing"
            case .books: "📚 Books"
            }
        }

        var list: (name: String, kind: ItemList.Kind, icon: String) {
            switch self {
            case .groceries: ("Groceries", .shopping, "cart")
            case .gifts: ("Gift ideas", .ideas, "gift")
            case .watch: ("Movies & shows", .ideas, "film")
            case .restaurants: ("Restaurants to try", .places, "fork.knife")
            case .trips: ("Packing", .packing, "suitcase")
            case .books: ("Books", .ideas, "book")
            }
        }
    }

    /// When your day runs.
    enum Day: String, Codable, CaseIterable, Identifiable {
        case early, regular, nightOwl
        var id: String { rawValue }

        var label: String {
            switch self {
            case .early: "🐓 Early bird"
            case .regular: "☀️ Regular"
            case .nightOwl: "🦉 Night owl"
            }
        }

        var detail: String {
            switch self {
            case .early: "Morning rundown 6:30, quiet from 9 PM"
            case .regular: "Morning rundown 8, quiet from 10 PM"
            case .nightOwl: "Morning rundown 10, quiet from 12:30 AM"
            }
        }

        /// The hours wait. puts things in. Regular: learned from you, like before.
        var hours: Slotting.Window? {
            switch self {
            case .early: Slotting.Window(start: 6 * 60, end: 21 * 60)
            case .regular: nil
            case .nightOwl: Slotting.Window(start: 10 * 60, end: 23 * 60 + 30)
            }
        }

        /// When the evening "tell me about your day" starts.
        var debriefHour: Int {
            switch self {
            case .early: 17
            case .regular: 18
            case .nightOwl: 20
            }
        }
    }

    var planning: Planning = .inBetween
    var plate: Set<Plate> = [.life]
    var starters: Set<Starter> = []
    var day: Day = .regular

    // MARK: - What the answers change

    /// The brief, the evening sweep, quiet hours and how pushy reminders are.
    var notificationRules: NotificationRules {
        var rules = NotificationRules()
        switch day {
        case .early:
            (rules.briefHour, rules.briefMinute) = (6, 30)
            (rules.sweepHour, rules.sweepMinute) = (19, 30)
            (rules.quietStartHour, rules.quietStartMinute) = (21, 0)
            (rules.quietEndHour, rules.quietEndMinute) = (6, 0)
        case .regular:
            break
        case .nightOwl:
            (rules.briefHour, rules.briefMinute) = (10, 0)
            (rules.sweepHour, rules.sweepMinute) = (22, 0)
            (rules.quietStartHour, rules.quietStartMinute) = (0, 30)
            (rules.quietEndHour, rules.quietEndMinute) = (9, 30)
        }
        rules.planning = planning
        return rules
    }

    /// How often unfinished things come back.
    var resurfaceRules: ResurfaceRules {
        var rules = ResurfaceRules()
        switch planning {
        case .byTheHour:
            rules.niceIntervals = [5, 10, 10]
            rules.mustEvery = 2
        case .inBetween:
            break
        case .messy:
            rules.niceIntervals = [10, 21, 21]
            rules.mustEvery = 4
            rules.waitingEvery = 4
        }
        return rules
    }

    var areasOn: Bool { plate.contains(.school) || plate.contains(.work) }

    // MARK: - Saving

    static let doneKey = "setupDone"
    /// Check-ins switched off in setup: the app doesn't ask iPhone for notifications on its own.
    static let notificationsOffKey = "setupNotificationsOff"
    static let answersKey = "setupAnswers"
    private static let memoryKey = "setupMemoryId"

    /// What was answered, or the defaults (which behave like before the questions).
    static func current(_ defaults: UserDefaults = .standard) -> SetupAnswers {
        guard let data = defaults.data(forKey: answersKey),
              let answers = try? JSONDecoder().decode(SetupAnswers.self, from: data) else { return SetupAnswers() }
        return answers
    }

    static func save(_ answers: SetupAnswers, _ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(answers), forKey: answersKey)
        defaults.set(true, forKey: doneKey)
        defaults.set(answers.areasOn, forKey: Areas.enabledKey)
        if !answers.areasOn { defaults.removeObject(forKey: AreaFilter.storageKey) }
        Rhythm.save(answers.day.hours, defaults)
    }

    /// A work or school schedule puts that on my plate (and turns on school & work).
    static func addToPlate(_ area: Item.Area, _ defaults: UserDefaults = .standard) {
        let plate: Plate
        switch area {
        case .work: plate = .work
        case .school: plate = .school
        case .personal: return
        }
        var answers = current(defaults)
        guard !answers.plate.contains(plate) else { return }
        answers.plate.insert(plate)
        defaults.set(try? JSONEncoder().encode(answers), forKey: answersKey)
        defaults.set(true, forKey: Areas.enabledKey)
    }

    /// Signed out: the next person answers for themselves.
    static func reset(_ defaults: UserDefaults = .standard) {
        let ideaKeys = [Ideas.enabledKey, Ideas.notNowKey, Ideas.nudgedKey, Ideas.offMoodsKey, Ideas.countsKey,
                        Ideas.hiddenKey, Ideas.alwaysKey, Ideas.showKey,
                        // Old Find times setting.
                        "findTimesSkipAsk",
                        // Old "Later" list from the Do this now card.
                        "focusSkipped", "focusSkippedDay"]
        for key in [answersKey, doneKey, memoryKey, Areas.enabledKey, AreaFilter.storageKey, "firstLookSeen3", "hoursCardSeen",
                    notificationsOffKey, FreshStart.key] + FirstVisitHint.Place.allCases.map(\.key)
            + ideaKeys {
            defaults.removeObject(forKey: key)
        }
        Rhythm.save(nil, defaults)
    }

    /// Saves, makes the starter lists that aren't there yet, and tells the chat how you plan.
    @MainActor
    static func apply(_ answers: SetupAnswers, store: ItemStore, defaults: UserDefaults = .standard) {
        save(answers, defaults)
        let existing = Set(store.lists.map { $0.name.lowercased() })
        for starter in Starter.allCases where answers.starters.contains(starter) {
            let list = starter.list
            if !existing.contains(list.name.lowercased()) {
                _ = store.createList(name: list.name, kind: list.kind, icon: list.icon)
            }
        }
        if let old = defaults.string(forKey: memoryKey), let memory = store.memories.first(where: { $0.id == old }) {
            store.forget(memory)
        }
        let memory = store.remember(answers.planning.memory, category: .routine, source: .me)
        defaults.set(memory?.id, forKey: memoryKey)
        // New brief and quiet hours: plan the reminders again.
        NotificationScheduler.shared.reschedule(items: store.items)
    }
}
