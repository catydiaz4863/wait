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

        func title(for purpose: ItemList.Purpose?) -> String {
            switch self {
            case .ratings: return "Ratings"
            case .quantity: return "Quantity"
            case .claims: return "Who's getting it"
            case .place: return purpose == .get ? "Store or place" : "Place"
            case .link: return "Link"
            case .tags: return "Tags"
            case .plan: return "Plan it"
            case .forWho: return purpose == .get ? "For who" : "With who"
            }
        }

        func example(for purpose: ItemList.Purpose?) -> String {
            switch self {
            case .ratings: return "Taste ⭐⭐⭐⭐ · up to 3"
            case .quantity: return "Eggs × 2"
            case .claims: return "“I'll get it” when shared"
            case .place: return purpose == .get ? "Where to get it" : "Address and map"
            case .link: return purpose == .get ? "Where to buy it" : "Opens from the list"
            case .tags: return purpose == .get ? "“dairy”, “Costco”" : "“date night”, “quick”"
            case .plan: return "Turn one into a plan"
            case .forWho: return purpose == .get ? "Gifts stay hidden from them" : "A person or a 🔒 circle"
            }
        }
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

    /// Only what the purpose offers shows; the rest is kept, just hidden.
    func masked(for purpose: ItemList.Purpose?) -> ListAddOns {
        var shown = self
        let offered = purpose?.offers ?? AddOn.allCases.filter { $0 != .claims }
        for addOn in AddOn.allCases where !offered.contains(addOn) { shown.set(addOn, false) }
        return shown
    }

    /// What an old list already uses (50.6), and why: only these start on.
    static func used(by entries: [ListEntry], in list: ItemList, for purpose: ItemList.Purpose)
        -> (addOns: ListAddOns, why: [AddOn: String]) {
        var picked = ListAddOns()
        var why: [AddOn: String] = [:]
        func say(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 thing \(one)" : "\(n) things \(many)" }
        let counts: [(AddOn, Int, (Int) -> String)] = [
            (.quantity, entries.filter { ($0.quantity ?? 1) > 1 }.count, { say($0, "has more than 1", "have more than 1") }),
            (.place, entries.filter { $0.place != nil }.count, { say($0, "has an address", "have addresses") }),
            (.link, entries.filter { $0.link != nil }.count, { say($0, "has a link", "have links") }),
            (.tags, entries.filter { !($0.tags ?? []).isEmpty }.count, { say($0, "has tags", "have tags") }),
            (.forWho, entries.filter { $0.forWho != nil }.count, { say($0, "says who", "say who") }),
            (.ratings, entries.filter { !($0.ratings ?? [:]).isEmpty }.count, { say($0, "is rated", "are rated") }),
        ]
        for (addOn, count, text) in counts where count > 0 && purpose.offers.contains(addOn) {
            picked.set(addOn, true)
            why[addOn] = text(count)
        }
        if picked.has(.ratings), let scales = list.addOns?.ratings, !scales.isEmpty { picked.ratings = scales }
        return (picked, why)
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
    /// The add-ons it has: the ones picked, or what its kind always had, showing only what
    /// its purpose offers (50.0).
    var features: ListAddOns { (addOns ?? .defaults(for: kind)).masked(for: purpose) }
}

/// A ready-made list (48.2): just a list with add-ons already on.
struct ListStarter: Identifiable, Equatable {
    let name: String
    let emoji: String
    let icon: String
    let kind: ItemList.Kind
    let purpose: ItemList.Purpose
    let addOns: ListAddOns
    var id: String { name }

    /// Most-used first. Each turns on only a few add-ons, and step 2 shows which (50.2).
    static let all: [ListStarter] = [
        ListStarter(name: "Groceries", emoji: "🛒", icon: "cart", kind: .shopping, purpose: .get,
                    addOns: ListAddOns(quantity: true, claims: true)),
        ListStarter(name: "Restaurants", emoji: "🍜", icon: "fork.knife", kind: .places, purpose: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Taste", style: .stars),
                                                 RatingScale(name: "Price", style: .money),
                                                 RatingScale(name: "Vibe", style: .hearts)],
                                       place: true, tags: true)),
        ListStarter(name: "Movies", emoji: "🎬", icon: "film", kind: .ideas, purpose: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Rating", style: .stars)], tags: true)),
        ListStarter(name: "Gifts", emoji: "🎁", icon: "gift", kind: .ideas, purpose: .get,
                    addOns: ListAddOns(link: true, forWho: true, claims: true)),
        ListStarter(name: "Wish list", emoji: "✨", icon: "sparkles", kind: .ideas, purpose: .get,
                    addOns: ListAddOns(link: true, claims: true)),
        ListStarter(name: "Date ideas", emoji: "💡", icon: "lightbulb", kind: .ideas, purpose: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Want to", style: .votes)], place: true, plan: true)),
        ListStarter(name: "Recipes", emoji: "🍳", icon: "frying.pan", kind: .ideas, purpose: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Taste", style: .stars)], link: true, tags: true)),
        ListStarter(name: "Packing", emoji: "🧳", icon: "suitcase", kind: .packing, purpose: .get,
                    addOns: ListAddOns(quantity: true)),
        ListStarter(name: "Job hunt", emoji: "💼", icon: "briefcase", kind: .general, purpose: .todo,
                    addOns: ListAddOns(link: true, tags: true)),
    ]
}
