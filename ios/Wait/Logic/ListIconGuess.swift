import Foundation

/// wait.'s guess at a list's icon from its name, for lists where I haven't picked one:
/// "Recipes" → a pan, "Vision Board Party" → a party popper. Nil when nothing fits, and the
/// list's kind decides. Icons are Apple's SF Symbols, the same ones iOS uses everywhere.
enum ListIconGuess {
    /// First match wins, so the more telling words come first ("Party food" is a party).
    /// One-word keys match a whole word or its plural; keys with a space or a dash match
    /// anywhere in the name.
    static let pairs: [(keys: [String], symbol: String)] = [
        (["to-do", "todo", "to do", "task", "chore", "checklist"], "checklist"),
        (["birthday", "bday"], "birthday.cake"),
        (["party", "parties", "celebration", "vision board", "new year", "posada"], "party.popper"),
        (["wedding", "engagement"], "heart.circle"),
        (["christmas", "gift", "present", "holiday"], "gift"),
        (["wish", "wishlist"], "sparkles"),
        (["recipe", "cook", "cooking", "baking", "bake", "meal", "dinner", "lunch", "breakfast"], "frying.pan"),
        (["grocery", "groceries", "shopping", "costco", "target", "walmart", "pantry"], "cart"),
        (["coffee", "cafe", "café", "tea"], "cup.and.saucer"),
        (["drink", "bar", "cocktail", "wine", "beer"], "wineglass"),
        (["restaurant", "food", "eat", "brunch", "taco", "pizza", "sushi"], "fork.knife"),
        (["movie", "film", "show", "tv", "watch", "netflix"], "film"),
        (["book", "read", "reading", "library"], "books.vertical"),
        (["music", "song", "playlist", "album", "concert"], "music.note"),
        (["podcast"], "mic"),
        (["trip", "travel", "vacation", "flight", "airport"], "airplane"),
        (["pack", "packing", "luggage", "suitcase"], "suitcase"),
        (["camping", "camp", "hike", "hiking", "outdoor"], "tent"),
        (["beach"], "beach.umbrella"),
        (["outfit", "clothes", "closet", "wardrobe", "fashion"], "tshirt"),
        (["makeup", "beauty", "skincare", "hair"], "comb"),
        (["workout", "gym", "fitness", "exercise", "run", "running", "yoga"], "dumbbell"),
        (["health", "doctor", "medicine", "meds", "pharmacy"], "cross.case"),
        (["plant", "garden", "flower"], "leaf"),
        (["pet", "dog", "puppy", "cat", "kitty", "vet"], "pawprint"),
        (["baby", "kid", "kids", "nursery"], "figure.and.child.holdinghands"),
        (["home", "house", "apartment", "decor", "furniture", "move", "moving"], "house"),
        (["car", "auto"], "car"),
        (["school", "class", "study", "homework", "college"], "graduationcap"),
        (["job", "work", "career", "office", "interview"], "briefcase"),
        (["money", "budget", "bill", "bills", "finance", "savings", "expense"], "dollarsign.circle"),
        (["feedback", "bug", "bugs", "app"], "bubble.left.and.bubble.right"),
        (["idea", "ideas", "brainstorm"], "lightbulb"),
        (["goal", "goals", "resolution", "resolutions"], "target"),
        (["journal", "diary"], "book.closed"),
        (["note", "notes"], "note.text"),
        (["game", "games", "gaming"], "gamecontroller"),
        (["date", "dates", "love", "romance"], "heart"),
        (["place", "places", "spot", "spots", "visit"], "mappin.and.ellipse"),
        (["photo", "photos", "picture"], "camera"),
        (["art", "craft", "crafts", "diy", "paint"], "paintpalette"),
        (["friend", "friends", "people", "family"], "person.2"),
    ]

    static func symbol(for name: String) -> String? {
        let lower = name.lowercased()
        let words = Set(lower.split(whereSeparator: { !$0.isLetter }).map(String.init))
        for pair in pairs {
            for key in pair.keys {
                if key.contains(" ") || key.contains("-") {
                    if lower.contains(key) { return pair.symbol }
                } else if words.contains(key) || words.contains(key + "s") || words.contains(key + "es") {
                    return pair.symbol
                }
            }
        }
        return nil
    }
}
