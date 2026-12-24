import Foundation

/// A rating a list can have (48.3): up to 3 per list, each in its own style. Everyone on
/// a shared list rates on their own.
struct RatingScale: Codable, Equatable, Hashable, Identifiable {
    enum Style: String, Codable, CaseIterable, Identifiable {
        case stars, hearts, fire, money, ten, yesNo, votes
        var id: String { rawValue }

        /// The highest value: ⭐ out of 5, ❤️ 🔥 💲 out of 3, 1 to 10, no/maybe/yes, 👍 once.
        var top: Int {
            switch self {
            case .stars: return 5
            case .hearts, .fire, .money, .yesNo: return 3
            case .ten: return 10
            case .votes: return 1
            }
        }

        /// What the chip shows when picking a style.
        var chip: String {
            switch self {
            case .stars: return "⭐"
            case .hearts: return "❤️"
            case .fire: return "🔥"
            case .money: return "💲"
            case .ten: return "1–10"
            case .yesNo: return "Y/N"
            case .votes: return "👍"
            }
        }

        var title: String {
            switch self {
            case .stars: return "Stars"
            case .hearts: return "Hearts"
            case .fire: return "Fire"
            case .money: return "Price"
            case .ten: return "1 to 10"
            case .yesNo: return "Yes / maybe / no"
            case .votes: return "Votes"
            }
        }

        /// The icon repeated for a value: "⭐⭐⭐⭐". Nil for the ones shown as words.
        var icon: String? {
            switch self {
            case .stars: return "⭐"
            case .hearts: return "❤️"
            case .fire: return "🔥"
            case .money: return "💲"
            case .ten, .yesNo, .votes: return nil
            }
        }

        /// "⭐⭐⭐⭐", "8/10", "Maybe", "👍".
        func text(_ value: Int) -> String {
            let value = min(max(value, 1), top)
            if let icon { return String(repeating: icon, count: value) }
            switch self {
            case .ten: return "\(value)/10"
            case .yesNo: return ["No", "Maybe", "Yes"][value - 1]
            default: return "👍"
            }
        }
    }

    var id: String = UUID().uuidString
    var name: String
    var style: Style
    /// Your own rating's icon (53.3): 😂 counts like ❤️ (out of 3). Older apps show the
    /// style's own icon, so nothing breaks for them.
    var emoji: String?

    init(id: String = UUID().uuidString, name: String, style: Style, emoji: String? = nil) {
        self.id = id
        self.name = name
        self.style = style
        self.emoji = emoji
    }

    /// "⭐", "😂". Nil for the ones shown as words.
    var icon: String? { emoji ?? style.icon }

    /// "⭐⭐⭐⭐", "😂😂", "8/10", "Maybe", "👍".
    func text(_ value: Int) -> String {
        guard let emoji else { return style.text(value) }
        return String(repeating: emoji, count: min(max(value, 1), style.top))
    }

    /// The looks to pick from: each style, and 😂 (53.3).
    struct Look: Identifiable, Equatable {
        let chip: String
        let title: String
        let style: Style
        var emoji: String?
        var id: String { chip }

        static let all: [Look] = Style.allCases.flatMap { style -> [Look] in
            let look = Look(chip: style.chip, title: style.title, style: style)
            return style == .fire ? [look, Look(chip: "😂", title: "Laughs", style: .hearts, emoji: "😂")] : [look]
        }
        /// Your own rating in Make your own: ⭐🔥❤️😂💲 or 1–10.
        static let own: [Look] = all.filter { ![.yesNo, .votes].contains($0.style) }

        func matches(_ scale: RatingScale) -> Bool { scale.style == style && scale.emoji == emoji }
    }
}

/// Your own field (53): you name it, and it's a text box unless you pick what goes in it.
/// Things keep what was typed: removing a field hides it, adding it back brings it back.
struct OwnField: Codable, Equatable, Hashable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case text, number, money, yesNo, pickOne, date
        var id: String { rawValue }

        var emoji: String {
            switch self {
            case .text: return "✏️"
            case .number: return "🔢"
            case .money: return "💲"
            case .yesNo: return "✅"
            case .pickOne: return "🔘"
            case .date: return "📅"
            }
        }

        var title: String {
            switch self {
            case .text: return "Text"
            case .number: return "Number"
            case .money: return "Money"
            case .yesNo: return "Yes / No"
            case .pickOne: return "Pick one"
            case .date: return "Date"
            }
        }

        var chip: String { "\(emoji) \(title)" }
        /// Pick one and Yes / No become filter chips on their own (53.5).
        var filters: Bool { self == .pickOne || self == .yesNo }
    }

    var id: String = UUID().uuidString
    var name: String
    var kind: Kind = .text
    /// Its own icon ("✍️ Author"); otherwise the kind's.
    var emoji: String?
    /// Pick one: typed once (53.2).
    var choices: [String] = []
    /// Removed by the owner: hidden, and things keep their values.
    var removed = false

    init(id: String = UUID().uuidString, name: String, kind: Kind = .text, emoji: String? = nil,
         choices: [String] = [], removed: Bool = false) {
        self.id = id
        self.name = name
        self.kind = kind
        self.emoji = emoji
        self.choices = choices
        self.removed = removed
    }

    /// Fields from a newer app decode with what this one knows: an unknown kind is text.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = Kind(rawValue: (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "") ?? .text
        emoji = try? c.decodeIfPresent(String.self, forKey: .emoji)
        choices = (try? c.decodeIfPresent([String].self, forKey: .choices)) ?? []
        removed = (try? c.decodeIfPresent(Bool.self, forKey: .removed)) ?? false
    }

    /// "✍️ Author".
    var label: String { "\(emoji ?? kind.emoji) \(name)" }

    /// How a value reads in a row's quiet line (53.5): "Susanna Clarke", "476 pages",
    /// "$18.99", "✅ Signed copy", "Kindle", "📅 Dec 3". Nil when there's nothing to say.
    func display(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        switch kind {
        case .text, .pickOne: return value
        case .number: return name.isEmpty ? value : "\(value) \(name.lowercased())"
        case .money: return "$\(value)"
        case .yesNo:
            guard value == Self.yes else { return nil }
            let plain = name.trimmingCharacters(in: CharacterSet(charactersIn: "? "))
            return "✅ \(plain)"
        case .date:
            guard let date = Self.day(value) else { return nil }
            return "📅 " + date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    /// A Yes / No value when on.
    static let yes = "yes"

    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()

    /// Dates are kept as a plain day ("2026-12-03"), the same on every phone.
    static func day(_ value: String) -> Date? { dayFormat.date(from: value) }
    static func day(_ date: Date) -> String { dayFormat.string(from: date) }
}

/// What a list's things can have (48.3). Turn on only what a list needs; turning one off
/// hides it and nothing is lost.
struct ListAddOns: Codable, Equatable {
    static let maxRatings = 3

    /// One add-on, as a tile (50.2).
    enum AddOn: String, CaseIterable, Identifiable {
        case ratings, quantity, claims, place, link, tags, plan, forWho, price, recipe, photos
        var id: String { rawValue }

        var emoji: String {
            switch self {
            case .ratings: return "⭐"
            case .quantity: return "🔢"
            case .claims: return "🙋"
            case .place: return "📍"
            case .link: return "🔗"
            case .tags: return "🏷"
            case .plan: return "📅"
            case .forWho: return "🙂"
            case .price: return "💲"
            case .recipe: return "🍳"
            case .photos: return "🖼"
            }
        }

        var title: String {
            switch self {
            case .ratings: return "Rating"
            case .quantity: return "How many"
            case .claims: return "Who's getting it"
            case .place: return "Place"
            case .link: return "Link"
            case .tags: return "Tags"
            case .plan: return "Plan it"
            case .forWho: return "For who"
            case .price: return "Price"
            case .recipe: return "Recipe"
            case .photos: return "Pictures"
            }
        }

        var example: String {
            switch self {
            case .ratings: return "Stars, hearts, 1–10, 👍 votes · up to 3"
            case .quantity: return "Eggs × 2"
            case .claims: return "“I'll get it” when shared"
            case .place: return "Type it, or find it on the map"
            case .link: return "Opens from the list"
            case .tags: return "“date night”, “quick”"
            case .plan: return "Turn one into a plan"
            case .forWho: return "A person or a 🔒 circle"
            case .price: return "“$24” on a thing, and a total"
            case .recipe: return "Ingredients and steps"
            case .photos: return "A photo on each thing · rows or a grid"
            }
        }

        /// The ones people can turn on.
        static var offered: [AddOn] { allCases }

        /// What it says on a chip: "⭐ Rating".
        var chip: String { "\(emoji) \(title)" }
    }

    var ratings: [RatingScale] = []
    /// Paste one, the title fills in.
    var link = false
    /// Where it is, from the map.
    var place = false
    /// "date night", "quick".
    var tags = false
    /// "Eggs × 2".
    var quantity = false
    /// 📅 Plan it: turn one into a plan.
    var plan = false
    /// For / with who: a person or a circle.
    var forWho = false
    /// 🙋 Who's getting it (50): "I'll get it" on shared 🛒 lists only.
    var claims = false
    /// 💲 Price (59): a price on each thing, and a total at the top.
    var price = false
    /// The total at the top (59.1): on unless turned off.
    var priceTotal: Bool?
    var showsTotal: Bool { price && (priceTotal ?? true) }
    /// 🍳 Recipe (59.3): ingredients, steps, time and how many it serves.
    var recipe = false
    /// 🖼 Pictures (64): a photo on each thing, kept on this phone.
    var photos = false
    /// 📸 A diary (65): no checking, each thing has a day, newest first. Not something
    /// each thing has, so it isn't an AddOn tile: it's a switch like 📒 Keep what's done.
    var diary = false
    /// Your own fields (53), in order. Removed ones stay here, hidden.
    var own: [OwnField] = []
    /// 💬 Comments on shared lists (54.5): on unless the owner turns them off.
    var comments: Bool?
    /// 🪜 Stages (55), in order: the same for everyone on the list.
    var stages: [ListStage]?
    /// Stages that are on (at least two).
    var liveStages: [ListStage]? { (stages?.count ?? 0) >= 2 ? stages : nil }
    var commentsOn: Bool { comments ?? true }

    init(ratings: [RatingScale] = [], link: Bool = false, place: Bool = false, tags: Bool = false,
         quantity: Bool = false, plan: Bool = false, forWho: Bool = false, claims: Bool = false,
         own: [OwnField] = [], stages: [ListStage]? = nil) {
        self.own = own
        self.stages = stages
        self.ratings = ratings
        self.link = link
        self.place = place
        self.tags = tags
        self.quantity = quantity
        self.plan = plan
        self.forWho = forWho
        self.claims = claims
    }

    /// Add-ons saved by a newer app decode here with what this one knows.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ratings = Array((try c.decodeIfPresent([RatingScale].self, forKey: .ratings) ?? []).prefix(Self.maxRatings))
        link = try c.decodeIfPresent(Bool.self, forKey: .link) ?? false
        place = try c.decodeIfPresent(Bool.self, forKey: .place) ?? false
        tags = try c.decodeIfPresent(Bool.self, forKey: .tags) ?? false
        quantity = try c.decodeIfPresent(Bool.self, forKey: .quantity) ?? false
        plan = try c.decodeIfPresent(Bool.self, forKey: .plan) ?? false
        forWho = try c.decodeIfPresent(Bool.self, forKey: .forWho) ?? false
        claims = try c.decodeIfPresent(Bool.self, forKey: .claims) ?? false
        price = (try? c.decodeIfPresent(Bool.self, forKey: .price)) ?? false
        priceTotal = try? c.decodeIfPresent(Bool.self, forKey: .priceTotal)
        recipe = (try? c.decodeIfPresent(Bool.self, forKey: .recipe)) ?? false
        photos = (try? c.decodeIfPresent(Bool.self, forKey: .photos)) ?? false
        diary = (try? c.decodeIfPresent(Bool.self, forKey: .diary)) ?? false
        own = (try? c.decodeIfPresent([OwnField].self, forKey: .own)) ?? []
        comments = try? c.decodeIfPresent(Bool.self, forKey: .comments)
        stages = try? c.decodeIfPresent([ListStage].self, forKey: .stages)
    }

    /// Own fields that show (not removed), in order.
    var liveOwn: [OwnField] { own.filter { !$0.removed } }
    /// Own fields that are filter chips (53.5).
    var filterFields: [OwnField] { liveOwn.filter { $0.kind.filters } }

    func has(_ addOn: AddOn) -> Bool {
        switch addOn {
        case .ratings: return !ratings.isEmpty
        case .quantity: return quantity
        case .claims: return claims
        case .place: return place
        case .link: return link
        case .tags: return tags
        case .plan: return plan
        case .forWho: return forWho
        case .price: return price
        case .recipe: return recipe
        case .photos: return photos
        }
    }

    /// Ratings turned on start with one ⭐ rating; renamed or added to in ••• › Add-ons.
    mutating func set(_ addOn: AddOn, _ on: Bool) {
        switch addOn {
        case .ratings: ratings = on ? (ratings.isEmpty ? [RatingScale(name: "Rating", style: .stars)] : ratings) : []
        case .quantity: quantity = on
        case .claims: claims = on
        case .place: place = on
        case .link: link = on
        case .tags: tags = on
        case .plan: plan = on
        case .forWho: forWho = on
        case .price: price = on
        case .recipe: recipe = on
        case .photos: photos = on
        }
    }

    /// What an old list already uses (51.8): only these start on, so nothing typed
    /// disappears and nothing unused shows. Ratings keep their names.
    static func used(by entries: [ListEntry], in list: ItemList) -> ListAddOns {
        var picked = ListAddOns()
        let live = entries.filter { $0.deletedAt == nil }
        if live.contains(where: { ($0.quantity ?? 1) > 1 }) { picked.quantity = true }
        if live.contains(where: { $0.place != nil || $0.location != nil }) { picked.place = true }
        if live.contains(where: { $0.link != nil }) { picked.link = true }
        if live.contains(where: { !($0.tags ?? []).isEmpty }) { picked.tags = true }
        if live.contains(where: { $0.forWho != nil }) { picked.forWho = true }
        if live.contains(where: { $0.price != nil }) { picked.price = true }
        if live.contains(where: { !($0.ingredients ?? []).isEmpty || !($0.steps ?? []).isEmpty }) { picked.recipe = true }
        if live.contains(where: { $0.photo != nil }) { picked.photos = true }
        if live.contains(where: { !($0.ratings ?? [:]).isEmpty }) {
            let scales = list.addOns?.ratings ?? []
            picked.ratings = scales.isEmpty ? [RatingScale(name: "Rating", style: .stars)] : scales
        }
        // What it already had turned on and is still in use stays; claims and plans too.
        if let had = list.addOns {
            if had.claims { picked.claims = true }
            if had.plan { picked.plan = true }
            if had.diary { picked.diary = true }
        }
        return picked
    }

    /// Lists from before add-ons keep working the way they did.
    static func defaults(for kind: ItemList.Kind) -> ListAddOns {
        switch kind {
        case .places: return ListAddOns(place: true, plan: true)
        case .shopping: return ListAddOns(quantity: true)
        case .ideas: return ListAddOns(link: true, place: true)
        case .packing: return ListAddOns(place: true, quantity: true)
        case .general: return ListAddOns(place: true)
        }
    }

    var hasRatings: Bool { !ratings.isEmpty }

    /// The same add-ons with 🖼 Pictures on or off (64), for the templates.
    func with(photos: Bool) -> ListAddOns {
        var copy = self
        copy.photos = photos
        return copy
    }
    /// The same add-ons as a 📸 diary (65), for the templates.
    func with(diary: Bool) -> ListAddOns {
        var copy = self
        copy.diary = diary
        return copy
    }
    var hasVotes: Bool { ratings.contains { $0.style == .votes } }
}

extension ItemList {
    /// Its fields (51): the ones picked, or, on a list not moved over yet, what its kind had.
    var features: ListAddOns { addOns ?? .defaults(for: kind) }
    /// 📸 A diary (65): dated things, no checking.
    var isDiary: Bool { features.diary }
}

/// A shortcut (52 A): it just taps a few chips. Nothing is locked; the kind only matters
/// behind the scenes (plans bring grocery lists, Home suggests places).
struct ListStarter: Identifiable, Equatable {
    let name: String
    let emoji: String
    let icon: String
    let kind: ItemList.Kind
    let addOns: ListAddOns
    /// 📒 Keep what's done.
    var keepsDone = false
    /// 📍 Pops up at stores.
    var stores = false
    /// ⏰ A diary whose daily reminder starts on (65.9).
    var reminds = false
    var id: String { name }

    static let all: [ListStarter] = [
        ListStarter(name: "Groceries", emoji: "🛒", icon: "cart", kind: .shopping,
                    addOns: ListAddOns(quantity: true, claims: true), stores: true),
        ListStarter(name: "Restaurants", emoji: "🍜", icon: "fork.knife", kind: .places,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Rating", style: .stars)], place: true),
                    keepsDone: true),
        ListStarter(name: "Movies", emoji: "🎬", icon: "film", kind: .ideas,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Rating", style: .stars)], tags: true),
                    keepsDone: true),
        ListStarter(name: "Books", emoji: "📚", icon: "books.vertical", kind: .ideas,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Rating", style: .stars)],
                                       own: [OwnField(id: "author", name: "Author", emoji: "✍️")]),
                    keepsDone: true),
        ListStarter(name: "Gifts", emoji: "🎁", icon: "gift", kind: .ideas,
                    addOns: ListAddOns(link: true, forWho: true, claims: true).with(photos: true)),
        ListStarter(name: "Wish list", emoji: "✨", icon: "sparkles", kind: .ideas,
                    addOns: ListAddOns(link: true, claims: true).with(photos: true)),
        ListStarter(name: "Outfits", emoji: "👕", icon: "tshirt", kind: .ideas,
                    addOns: ListAddOns(tags: true).with(photos: true), keepsDone: true),
        ListStarter(name: "Outfit of the day", emoji: "👕", icon: "camera", kind: .ideas,
                    addOns: ListAddOns(tags: true).with(photos: true).with(diary: true), keepsDone: true, reminds: true),
        ListStarter(name: "Journal", emoji: "✍️", icon: "book.closed", kind: .general,
                    addOns: ListAddOns().with(diary: true), keepsDone: true),
        ListStarter(name: "Notes", emoji: "📝", icon: "note.text", kind: .general,
                    addOns: ListAddOns(tags: true).with(diary: true), keepsDone: true),
        ListStarter(name: "Plant care", emoji: "🪴", icon: "leaf", kind: .general,
                    addOns: ListAddOns().with(photos: true).with(diary: true), keepsDone: true),
        ListStarter(name: "Reading log", emoji: "📖", icon: "book", kind: .ideas,
                    addOns: ListAddOns().with(diary: true), keepsDone: true),
        ListStarter(name: "Date ideas", emoji: "💡", icon: "lightbulb", kind: .ideas,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Want to", style: .votes)], place: true, plan: true),
                    keepsDone: true),
        ListStarter(name: "Recipes", emoji: "🍳", icon: "frying.pan", kind: .ideas,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Taste", style: .stars)], link: true, tags: true),
                    keepsDone: true),
        ListStarter(name: "Packing", emoji: "🧳", icon: "suitcase", kind: .packing,
                    addOns: ListAddOns(quantity: true)),
        ListStarter(name: "Job hunt", emoji: "💼", icon: "briefcase", kind: .general,
                    addOns: ListAddOns(link: true, tags: true)),
    ]
}
