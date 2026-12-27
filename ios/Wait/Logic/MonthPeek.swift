import Foundation

/// What a day's square in Month shows: one emoji and one word for the day's main
/// thing ("🍝 Maya"), plus "+2" for the rest. wait. picks the main thing; I can pick
/// another for any day, and that sticks. Pure logic, unit-tested; CalendarView draws it.
enum MonthPeek {
    struct Peek: Equatable {
        let item: Item
        let emoji: String
        let word: String
        /// How many other things are on the day.
        let more: Int
        /// I picked this one myself.
        let pinned: Bool
    }

    /// The square for one day, or nil when nothing's on it.
    static func peek(_ items: [Item], pinned: String? = nil) -> Peek? {
        guard let main = pick(items, pinned: pinned) else { return nil }
        return Peek(item: main, emoji: emoji(for: main), word: word(for: main),
                    more: items.count - 1, pinned: pinned != nil && main.id == pinned)
    }

    /// The one I pinned, if it's still on the day; else the one that stands out most.
    /// Ties go to the earliest, since the list is already in time order.
    static func pick(_ items: [Item], pinned: String? = nil) -> Item? {
        if let pinned, let mine = items.first(where: { $0.id == pinned }) { return mine }
        var best: (item: Item, score: Int)?
        for item in items {
            let score = score(item)
            if best == nil || score > best!.score { best = (item, score) }
        }
        return best?.item
    }

    /// Big one-off days first (a birthday, a trip), then plans with people, then other
    /// plans, then to-dos. Routines (the gym every Tuesday), work and school sink a bit,
    /// and anything done or crossed out sinks to the bottom.
    static func score(_ item: Item) -> Int {
        var score = 0
        let title = item.title.lowercased()
        if big.contains(where: { title.contains($0) }) || item.timePrecision == .range { score += 40 }
        if item.kind == .plan { score += 30 }
        if !(item.people ?? []).isEmpty || withName(item.title) != nil { score += 20 }
        if item.firmness == .locked { score += 5 }
        if item.dueAt != nil { score += 10 }
        if item.repeatRule != nil || item.seriesId != nil { score -= 10 }
        if item.area == .work || item.area == .school { score -= 15 }
        if item.status == .done || item.crossedOut == true { score -= 60 }
        if AnswerNeeded.isStandIn(item) { score -= 5 }
        if isHabit(item) { score -= 10 }
        return score
    }

    private static let big = ["birthday", "bday", "wedding", "graduation", "trip", "flight", "fly ", "vacation",
                              "christmas", "thanksgiving", "new year", "concert", "party", "funeral", "move ", "moving"]

    // MARK: - Habits

    /// Stand-ins start with this. Never saved.
    static let habitPrefix = "usual-"

    static func isHabit(_ item: Item) -> Bool { item.id.hasPrefix(habitPrefix) }

    /// Habits I asked to see on my calendar ("Show on my calendar"), at their usual
    /// times, as stand-ins for the squares: "Gym 💪", so the square uses the habit's
    /// own emoji. Habits with it off never show.
    static func habitItems(_ usuals: [Habits.Usual]) -> [Item] {
        usuals.map { usual in
            var item = Item(title: "\(usual.name) \(usual.emoji)")
            item.id = "\(habitPrefix)\(usual.habitId)-\(Int(usual.start.timeIntervalSince1970))"
            item.kind = .recurring
            item.timePrecision = .exact
            item.startAt = usual.start
            item.endAt = usual.end
            return item
        }
    }

    // MARK: - Emoji

    /// The emoji in the title if there is one ("Posada 🎄"), else a guess from the
    /// words, else one for what kind of thing it is.
    static func emoji(for item: Item) -> String {
        if AnswerNeeded.isStandIn(item) { return "⏳" }
        if let own = item.title.first(where: \.isPeekEmoji) { return String(own) }
        let title = " " + item.title.lowercased() + " "
        if let guess = guesses.first(where: { pair in pair.words.contains { title.contains($0) } }) {
            return guess.emoji
        }
        switch item.area {
        case .work: return "💼"
        case .school: return "📚"
        default: break
        }
        switch item.kind {
        case .plan: return (item.people ?? []).isEmpty ? "📅" : "👋"
        case .money: return "💸"
        case .loop: return "💬"
        case .recurring: return "🔁"
        case .task: return item.dueAt != nil ? "📝" : "✅"
        }
    }

    /// Words padded with spaces match whole words only (" run " isn't "brunch").
    private static let guesses: [(words: [String], emoji: String)] = [
        (["birthday", "bday"], "🎂"), (["wedding"], "💍"), (["graduation"], "🎓"),
        (["flight", " fly ", "airport"], "✈️"), (["trip", "vacation"], "🧳"),
        (["christmas", "posada", "xmas"], "🎄"), (["thanksgiving", "friendsgiving"], "🦃"),
        (["new year", "nye"], "🥂"), (["party"], "🎉"), (["concert", "show "], "🎶"),
        (["gym", "workout", "lift"], "💪"), ([" run ", " run", "jog"], "🏃"), (["yoga", "pilates"], "🧘"),
        (["swim"], "🏊"), (["hike"], "🥾"), (["soccer", "football"], "⚽"), (["basketball"], "🏀"),
        (["dinner"], "🍝"), (["lunch"], "🥗"), (["breakfast", "brunch"], "🥞"), (["coffee", "café", "cafe"], "☕"),
        (["drinks", " bar "], "🍸"), (["bbq", "cookout"], "🍖"), (["cook", "bake"], "🧑‍🍳"),
        (["movie", "movies", "film", "cinema"], "🎬"), (["game night", "games"], "🎲"),
        ([" date"], "❤️"), (["doctor", "dentist", "appointment", "therapy"], "🩺"), (["haircut", "hair "], "💇"),
        (["exam", "final", " test", "quiz", "midterm"], "📝"), (["homework", "essay", "paper", "project"], "📝"),
        (["class", "lecture", "study", "school"], "📚"), (["shift", "work", "meeting", "interview"], "💼"),
        (["shopping", "groceries", "grocery", "target"], "🛍️"), (["gift", "present"], "🎁"),
        (["rent", "bill", "pay "], "💸"), ([" call", "facetime"], "📞"), (["church", " mass "], "⛪"),
        (["laundry", "clean"], "🧺"), (["vet", " dog", "walk "], "🐶"), ([" read ", "book club"], "📖"),
        (["beach"], "🏖️"), (["museum"], "🖼️"), (["car "], "🚗"),
    ]

    // MARK: - Word

    /// One short word that says what the day is: "Work" for a work thing, the friend
    /// in "Dinner with Maya", else the title's first real word ("Gym", "Exam").
    static func word(for item: Item) -> String {
        if item.area == .work { return "Work" }
        if let name = withName(item.title) ?? item.people?.first { return name }
        let skip: Set<String> = ["a", "an", "the", "my", "go", "to", "get", "do", "with", "w/", "and"]
        let words = cleaned(item.title).split(separator: " ").map(String.init)
        let first = words.first { !skip.contains($0.lowercased()) } ?? words.first ?? item.title
        return first.prefix(1).uppercased() + first.dropFirst()
    }

    /// "Dinner with Maya" → "Maya"; "Coffee w/ Lu & Sam" → "Lu".
    static func withName(_ title: String) -> String? {
        let words = cleaned(title).split(separator: " ").map(String.init)
        guard let index = words.firstIndex(where: { ["with", "w/"].contains($0.lowercased()) }),
              index + 1 < words.count else { return nil }
        let name = words[index + 1].trimmingCharacters(in: .punctuationCharacters)
        guard let first = name.first, first.isUppercase else { return nil }
        return name
    }

    /// The title with its emoji taken out and its spaces tidied.
    private static func cleaned(_ title: String) -> String {
        String(title.filter { !$0.isPeekEmoji })
            .split(separator: " ").joined(separator: " ")
    }

    // MARK: - My picks

    /// Which thing I picked for each day, by day ("2026-12-27" → item id). On this
    /// phone only; a day with no pick lets wait. choose.
    struct Pins {
        static let key = "monthPeekPins"
        private let defaults: UserDefaults

        init(defaults: UserDefaults = .standard) { self.defaults = defaults }

        private var all: [String: String] { defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:] }

        func pinned(on day: Date, calendar: Calendar = .current) -> String? {
            all[Self.dayKey(day, calendar: calendar)]
        }

        /// nil = back to wait.'s pick.
        func pin(_ itemId: String?, on day: Date, calendar: Calendar = .current) {
            var pins = all
            pins[Self.dayKey(day, calendar: calendar)] = itemId
            defaults.set(pins, forKey: Self.key)
        }

        static func dayKey(_ day: Date, calendar: Calendar) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
    }
}

/// How Month draws its days (Settings › Calendars › Month shows).
enum MonthLook: String, CaseIterable, Identifiable {
    /// A square per day with its main thing: "🍝 Maya".
    case emoji
    /// The original: the number and a dot per thing.
    case dots

    static let key = "monthLook"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .emoji: return "Emoji and a word"
        case .dots: return "Dots"
        }
    }

    var detail: String {
        switch self {
        case .emoji: return "Each day shows its main thing, like 🍝 Maya. Hold a day to change it."
        case .dots: return "A dot for each thing. Simple and quiet."
        }
    }
}

private extension Character {
    /// 🎄, 🎂, ❤️: an emoji picture (not a digit, # or plain letter).
    var isPeekEmoji: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        return scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value > 0x238C)
    }
}
