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
        let text = " " + normalized(item.title) + " "
        if big.contains(where: { matches($0, text) }) || item.timePrecision == .range { score += 40 }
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

    private static let big = ["birthday*", "bday*", "wedding*", "graduation", "trip", "flight", "fly", "vacation",
                              "christmas", "thanksgiving", "new year*", "concert", "party", "funeral", "move", "moving",
                              "baby shower", "bridal shower", "anniversary", "quinceañera", "festival"]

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
    /// title's whole words (most specific first, so "baby shower" is 🍼, never 🚿),
    /// else one for what kind of thing it is. 💼 is only for work and 📚 for school.
    static func emoji(for item: Item) -> String {
        if AnswerNeeded.isStandIn(item) { return "⏳" }
        if let own = item.title.first(where: \.isPeekEmoji) { return String(own) }
        if let guess = guessEmoji(item.title) { return guess }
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

    /// The first entry with a phrase that's in the title as whole words. A phrase
    /// ending in * also matches longer words ("birthday*": "birthdays").
    static func guessEmoji(_ title: String) -> String? {
        let text = " " + normalized(title) + " "
        return guesses.first { guess in guess.phrases.contains { phrase in matches(phrase, text) } }?.emoji
    }

    /// `text` is a normalized title with a space on each side.
    private static func matches(_ phrase: String, _ text: String) -> Bool {
        phrase.hasSuffix("*") ? text.contains(" " + phrase.dropLast()) : text.contains(" " + phrase + " ")
    }

    /// "H-E-B run!" → "heb run"; "Mom's b-day" → "moms bday"; "Dr. Patel" → "dr patel".
    static func normalized(_ title: String) -> String {
        var out = ""
        for char in title.lowercased() {
            if char == "-" || char == "'" || char == "’" || char == "." { continue }
            out.append(char.isLetter || char.isNumber || char == "&" ? char : " ")
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    /// Most specific first: "baby shower" before "shower", "book club" before "meeting".
    private static let guesses: [(phrases: [String], emoji: String)] = [
        // Two words that mean something else together
        (["baby shower", "gender reveal", "sip and see"], "🍼"), (["bridal shower", "bachelorette*", "bachelor party"], "💐"),
        (["book club", "book swap", "library"], "📖"), (["game night", "board games", "trivia"], "🎲"),
        (["movie night", "watch party"], "🍿"), (["happy hour"], "🍸"), (["girls night", "ladies night"], "💃"),
        (["date night"], "❤️"), (["new year*", "nye"], "🥂"), (["christmas eve"], "🎁"),
        (["parent teacher", "open house"], "🏫"), (["oil change", "car wash", "car repair", "tires"], "🚗"),
        (["farmers market"], "🧺"), (["road trip"], "🚗"),
        // Stores, before "run" ("H-E-B run" is 🛒, not 🏃)
        (["heb", "groceries", "grocery", "costco", "walmart", "target", "trader joes", "aldi", "kroger", "publix", "sams"], "🛒"),
        // Big days and holidays
        (["birthday*", "bday*", "cumple*", "quinceañera", "quince"], "🎂"), (["wedding*", "engagement"], "💍"),
        (["anniversary"], "💕"), (["graduation", "grad party", "commencement"], "🎓"),
        (["funeral", "memorial"], "🕊️"), (["christmas", "xmas", "posada*"], "🎄"),
        (["thanksgiving", "friendsgiving"], "🦃"), (["halloween", "costume*"], "🎃"), (["easter"], "🐣"),
        (["hanukkah", "chanukah"], "🕎"), (["kwanzaa"], "🕯️"), (["diwali"], "🪔"), (["eid", "ramadan", "iftar"], "🌙"),
        (["valentine*", "galentine*"], "💘"), (["july 4th", "fourth of july", "4th of july"], "🎆"),
        (["mothers day"], "💐"), (["fathers day"], "👔"), (["baptism", "christening", "first communion"], "🕊️"),
        (["party", "celebration", "fiesta"], "🎉"),
        // Getting around
        (["flight", "fly", "airport", "layover"], "✈️"), (["trip", "vacation", "getaway", "travel*"], "🧳"),
        (["train"], "🚆"), (["move", "moving", "movers"], "📦"), (["camping", "campout"], "🏕️"), (["beach", "lake"], "🏖️"),
        // Health and looks
        (["nail*", "mani", "pedi", "manicure", "pedicure"], "💅"), (["haircut", "hair", "barber", "salon"], "💇"),
        (["lashes", "brows", "wax", "facial", "spa", "massage"], "🧖"),
        (["dentist", "orthodontist", "teeth"], "🦷"), (["eye doctor", "optometrist", "eye exam"], "👓"),
        (["doctor", "dr", "checkup", "physical", "clinic", "urgent care", "obgyn", "dermatologist"], "🩺"),
        (["therapy", "therapist", "counseling"], "🛋️"), (["vet"], "🐾"), (["pharmacy", "prescription*"], "💊"),
        // Moving my body
        (["gym", "workout", "lift*", "weights", "crossfit"], "💪"), (["run", "running", "jog*", "5k", "10k", "marathon"], "🏃"),
        (["yoga", "pilates", "barre", "stretch*"], "🧘"), (["swim*"], "🏊"), (["hike", "hiking", "trail"], "🥾"),
        (["soccer", "futbol"], "⚽"), (["football"], "🏈"), (["basketball"], "🏀"), (["baseball", "softball"], "⚾"),
        (["volleyball"], "🏐"), (["tennis", "pickleball"], "🎾"), (["golf"], "⛳"), (["bike", "cycling", "spin"], "🚴"),
        (["dance", "dancing", "salsa", "bachata"], "💃"),
        // Food and drinks
        (["breakfast", "brunch", "pancakes"], "🥞"), (["lunch"], "🥗"), (["dinner", "supper"], "🍝"),
        (["coffee", "cafe", "café", "starbucks", "latte"], "☕"), (["tea"], "🍵"), (["boba"], "🧋"),
        (["drinks", "bar", "wine", "brewery", "cocktails"], "🍸"), (["bbq", "barbecue", "cookout", "grill*"], "🍖"),
        (["tacos", "taco"], "🌮"), (["pizza"], "🍕"), (["sushi"], "🍣"), (["ice cream"], "🍦"),
        (["bake", "baking", "cake", "cookies"], "🧁"), (["cook", "cooking", "meal prep"], "🧑‍🍳"),
        (["picnic"], "🧺"), (["potluck"], "🥘"),
        // Out and about
        (["movie*", "film", "cinema", "theater", "theatre"], "🎬"), (["concert", "show", "gig", "festival"], "🎶"),
        (["museum", "gallery", "exhibit"], "🖼️"), (["zoo", "aquarium"], "🦁"), (["bowling"], "🎳"),
        (["karaoke"], "🎤"), (["game", "match"], "🏟️"), (["date"], "❤️"),
        // Errands and home
        (["shopping", "mall", "outlet*"], "🛍️"), (["gift*", "present*", "wrap"], "🎁"),
        (["laundry", "clean", "cleaning", "chores"], "🧺"), (["yard", "garden*", "mow", "lawn", "plants"], "🌱"),
        (["dog", "walk the dog", "puppy"], "🐶"), (["cat"], "🐱"), (["car", "dmv", "registration"], "🚗"),
        (["bank", "rent", "bill*", "pay", "taxes", "budget"], "💸"), (["package", "mail", "post office", "ups", "usps"], "📦"),
        (["call", "facetime", "zoom"], "📞"),
        // School (📚 for school things)
        (["exam", "exams", "final", "finals", "test", "quiz*", "midterm*"], "📝"), (["homework", "essay", "paper", "assignment", "project"], "📝"),
        (["class", "lecture", "lab", "study", "studying", "tutoring", "school", "seminar"], "📚"),
        // Work (💼 only for work words)
        (["shift", "work", "interview", "standup", "office", "clock in"], "💼"),
        // Faith and giving back
        (["church", "mass", "service", "bible study", "youth group"], "⛪"), (["volunteer*"], "🤝"),
        (["read", "reading", "book"], "📖"),
    ]

    // MARK: - Word

    /// One short word that says what the day is: "Work" for a work thing, the friend
    /// in "Dinner with Maya", else the title's first real word ("Gym", "Exam"), or two
    /// when they're short ("Book club"). A friend's name stands in only for a plain
    /// title like "Dinner" or "Coffee", never for one that says what it is.
    static func word(for item: Item) -> String {
        if item.area == .work { return "Work" }
        if let name = withName(item.title) { return name }
        let skip: Set<String> = ["a", "an", "the", "my", "go", "to", "get", "do", "with", "w/", "and"]
        let words = cleaned(item.title).split(separator: " ").map(String.init)
            .filter { !skip.contains($0.lowercased()) }
        guard let first = words.first else { return item.people?.first ?? item.title }
        if plain.contains(first.lowercased()), let name = item.people?.first { return name }
        var word = first
        if words.count > 1, !plain.contains(words[1].lowercased()), first.count + words[1].count < 9 {
            word += " " + words[1]
        }
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    /// Titles that don't say much alone: the friend's name says more.
    private static let plain: Set<String> = ["dinner", "lunch", "breakfast", "brunch", "coffee", "drinks", "call",
                                             "hangout", "hang", "meet", "meeting", "plans", "visit", "date", "facetime"]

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
