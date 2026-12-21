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

    init(ratings: [RatingScale] = [], link: Bool = false, place: Bool = false, tags: Bool = false,
         quantity: Bool = false, plan: Bool = false, forWho: Bool = false) {
        self.ratings = ratings
        self.link = link
        self.place = place
        self.tags = tags
        self.quantity = quantity
        self.plan = plan
        self.forWho = forWho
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
    /// The add-ons it has: the ones picked, or what its kind always had.
    var features: ListAddOns { addOns ?? .defaults(for: kind) }
}

/// A ready-made list (48.2): just a list with add-ons already on.
struct ListStarter: Identifiable, Equatable {
    let name: String
    let emoji: String
    let icon: String
    let kind: ItemList.Kind
    let style: ItemList.Style
    let addOns: ListAddOns
    var id: String { name }

    static let all: [ListStarter] = [
        ListStarter(name: "Recipes", emoji: "🍳", icon: "frying.pan", kind: .ideas, style: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Taste", style: .stars),
                                                 RatingScale(name: "Effort", style: .fire)],
                                       link: true, tags: true, plan: true)),
        ListStarter(name: "Gifts", emoji: "🎁", icon: "gift", kind: .ideas, style: .keep,
                    addOns: ListAddOns(link: true, tags: true, forWho: true)),
        ListStarter(name: "Wish list", emoji: "✨", icon: "sparkles", kind: .ideas, style: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Want", style: .hearts)], link: true)),
        ListStarter(name: "Restaurants", emoji: "🍜", icon: "fork.knife", kind: .places, style: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Taste", style: .stars),
                                                 RatingScale(name: "Price", style: .money),
                                                 RatingScale(name: "Vibe", style: .hearts)],
                                       link: true, place: true, tags: true, plan: true, forWho: true)),
        ListStarter(name: "Movies", emoji: "🎬", icon: "film", kind: .ideas, style: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Rating", style: .stars)],
                                       link: true, tags: true, plan: true, forWho: true)),
        ListStarter(name: "Date ideas", emoji: "💡", icon: "lightbulb", kind: .ideas, style: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Want to", style: .votes)],
                                       link: true, place: true, tags: true, plan: true)),
        ListStarter(name: "Job hunt", emoji: "💼", icon: "briefcase", kind: .general, style: .keep,
                    addOns: ListAddOns(ratings: [RatingScale(name: "Fit", style: .stars)], link: true, tags: true)),
        ListStarter(name: "Groceries", emoji: "🛒", icon: "cart", kind: .shopping, style: .gone,
                    addOns: ListAddOns(quantity: true)),
        ListStarter(name: "Packing", emoji: "🧳", icon: "suitcase", kind: .packing, style: .gone,
                    addOns: ListAddOns(quantity: true)),
    ]
}
