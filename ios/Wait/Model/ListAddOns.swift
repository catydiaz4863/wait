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

    init(id: String = UUID().uuidString, name: String, style: Style) {
        self.id = id
        self.name = name
        self.style = style
    }
}

/// What a list's things can have (48.3). Turn on only what a list needs; turning one off
/// hides it and nothing is lost.
struct ListAddOns: Codable, Equatable {
    static let maxRatings = 3

    /// One add-on, as a tile (50.2).
    enum AddOn: String, CaseIterable, Identifiable {
        case ratings, quantity, claims, place, link, tags, plan, forWho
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
            }
        }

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

    init(ratings: [RatingScale] = [], link: Bool = false, place: Bool = false, tags: Bool = false,
         quantity: Bool = false, plan: Bool = false, forWho: Bool = false, claims: Bool = false) {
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
    }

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
        if live.contains(where: { !($0.ratings ?? [:]).isEmpty }) {
            let scales = list.addOns?.ratings ?? []
            picked.ratings = scales.isEmpty ? [RatingScale(name: "Rating", style: .stars)] : scales
        }
        // What it already had turned on and is still in use stays; claims and plans too.
        if let had = list.addOns {
            if had.claims { picked.claims = true }
            if had.plan { picked.plan = true }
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
    var hasVotes: Bool { ratings.contains { $0.style == .votes } }
}

extension ItemList {
    /// Its fields (51): the ones picked, or, on a list not moved over yet, what its kind had.
    var features: ListAddOns { addOns ?? .defaults(for: kind) }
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
        ListStarter(name: "Gifts", emoji: "🎁", icon: "gift", kind: .ideas,
                    addOns: ListAddOns(link: true, forWho: true, claims: true)),
        ListStarter(name: "Wish list", emoji: "✨", icon: "sparkles", kind: .ideas,
                    addOns: ListAddOns(link: true, claims: true)),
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
