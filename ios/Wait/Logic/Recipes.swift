import Foundation

/// 🍳 Recipes on lists (59.3, 59.4). Pure, unit-tested.
enum Recipes {
    /// A pasted block → one per line: bullets and blank lines dropped, and for steps the
    /// "1." / "Step 2:" in front too (the list numbers them itself).
    static func lines(_ text: String, numbered: Bool = false) -> [String] {
        text.components(separatedBy: .newlines).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            for bullet in ["•", "-", "*", "–", "▢", "☐"] where line.hasPrefix(bullet) {
                line = String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespaces)
            }
            if numbered, let range = line.range(of: #"^(step\s*)?\d+[.):]\s*"#, options: [.regularExpression, .caseInsensitive]) {
                line = String(line[range.upperBound...])
            }
            return line.isEmpty ? nil : String(line.prefix(200))
        }
    }

    /// The quiet line on the list: "6 ingredients · ⏱ 3 hr". Nil with nothing yet.
    static func summary(_ entry: ListEntry) -> String? {
        var parts: [String] = []
        let count = entry.ingredients?.count ?? 0
        if count > 0 { parts.append(count == 1 ? "1 ingredient" : "\(count) ingredients") }
        if let minutes = entry.minutes, minutes > 0 { parts.append("⏱ \(time(minutes))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "⏱ 3 hr", "🍽 Serves 6", "🔗 tiktok.com".
    static func chips(_ entry: ListEntry) -> [String] {
        var out: [String] = []
        if let minutes = entry.minutes, minutes > 0 { out.append("⏱ \(time(minutes))") }
        if let serves = entry.serves, serves > 0 { out.append("🍽 Serves \(serves)") }
        if let host = ListItems.host(entry.link) { out.append("🔗 \(host)") }
        return out
    }

    /// "45 min", "1 hr", "1 hr 30 min".
    static func time(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    /// Lists an ingredient could go on: shopping ones (or ones that pop up at stores) first.
    static func targets(_ lists: [ItemList]) -> [ItemList] {
        let shopping = lists.filter { $0.kind == .shopping || $0.stores != nil }
        return shopping + lists.filter { list in !shopping.contains { $0.id == list.id } }
    }

    /// "2 Ancho chiles" and "ancho chiles" are the same thing on a grocery list.
    static func key(_ text: String) -> String {
        var words = text.lowercased().split(whereSeparator: { $0 == " " }).map(String.init)
        let units: Set<String> = ["lb", "lbs", "oz", "g", "kg", "cup", "cups", "tbsp", "tsp", "can", "cans", "pack", "bunch", "x"]
        while let first = words.first, first.allSatisfy({ $0.isNumber || $0 == "/" || $0 == "." }) || units.contains(first) {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    // MARK: - Easy to read (62)

    /// One ingredient line, split for the page: how much on the side, the thing next to it.
    struct Ingredient: Equatable {
        let amount: String?
        let name: String
    }

    private static let fractions = "½¼¾⅓⅔⅛"
    private static let wordNumbers: [String: String] = [
        "medio": "½", "media": "½", "half": "½", "un": "1", "una": "1", "uno": "1", "one": "1",
        "dos": "2", "two": "2", "tres": "3", "three": "3", "cuatro": "4", "four": "4",
    ]
    /// Units in English and Spanish, and how they show (long ones get shorter).
    private static let units: [String: String] = {
        var out: [String: String] = [:]
        for same in ["cup", "cups", "c", "tbsp", "tsp", "lb", "lbs", "oz", "g", "gr", "kg", "ml", "l",
                     "kilo", "kilos", "gramos", "grams", "gram", "litro", "litros", "liter", "liters",
                     "taza", "tazas", "cda", "cdas", "cdta", "cdtas", "cdita", "cditas", "pizca", "pizcas",
                     "pinch", "lata", "latas", "can", "cans", "diente", "dientes", "clove", "cloves",
                     "bunch", "manojo", "manojos", "rama", "ramas", "pieza", "piezas", "paquete", "paquetes",
                     "pack", "sobre", "sobres", "stick", "sticks", "barra", "barras", "pound", "pounds",
                     "ounce", "ounces", "slice", "slices", "rebanada", "rebanadas"] {
            out[same] = same
        }
        out["cucharada"] = "cda"; out["cucharadas"] = "cdas"
        out["cucharadita"] = "cdta"; out["cucharaditas"] = "cdtas"
        out["tablespoon"] = "tbsp"; out["tablespoons"] = "tbsp"
        out["teaspoon"] = "tsp"; out["teaspoons"] = "tsp"
        out["kilogramo"] = "kg"; out["kilogramos"] = "kg"
        return out
    }()

    /// "2 chayotes medianos" → 2 · chayotes medianos. "1 o 2 camotes" → 1–2 · camotes.
    /// "medio kilo de carne" → ½ kilo · carne. "Sal al gusto" → al gusto · Sal. Only how it
    /// shows: the saved line stays as typed.
    static func split(_ line: String) -> Ingredient {
        let text = line.trimmingCharacters(in: .whitespaces)
        let plain = Ingredient(amount: nil, name: text)
        // "Sal al gusto", "salt to taste", "pimienta a gusto".
        for phrase in ["al gusto", "a gusto", "to taste"] {
            if let range = text.range(of: phrase, options: [.caseInsensitive, .backwards, .anchored]) {
                let name = text[..<range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
                return name.isEmpty ? plain : Ingredient(amount: phrase, name: name)
            }
        }
        var words = text.split(separator: " ").map(String.init)
        // "1-2 limones" in one word.
        if let first = words.first, first.contains("-") {
            let parts = first.split(separator: "-").map(String.init)
            if parts.count == 2, let low = number(parts[0]), let top = number(parts[1]) {
                words[0] = low + "–" + top
            }
        }
        guard let first = words.first, let amount = number(first) ?? (first.contains("–") ? first : nil) else { return plain }
        // "un kilo", "una taza" yes; "un poco de sal" no.
        if ["un", "una", "uno", "one"].contains(first.lowercased()),
           words.count < 2 || units[words[1].lowercased()] == nil {
            return plain
        }
        words.removeFirst()
        var shown = amount
        // "1 1/2", "2 ½".
        if let next = words.first, next.contains("/") || next.allSatisfy({ fractions.contains($0) }), let more = number(next) {
            shown += " " + more
            words.removeFirst()
        }
        // "1 o 2", "1-2", "2 to 3", "2 a 3".
        if words.count >= 2, ["o", "or", "a", "to", "-", "–"].contains(words[0].lowercased()), let top = number(words[1]) {
            shown += "–" + top
            words.removeFirst(2)
        } else if let next = words.first, next.hasPrefix("-") || next.hasPrefix("–"), let top = number(String(next.dropFirst())) {
            shown += "–" + top
            words.removeFirst()
        }
        if let unit = words.first.flatMap({ units[$0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))] }) {
            shown += " " + unit
            words.removeFirst()
        }
        if let connector = words.first, ["de", "del", "of"].contains(connector.lowercased()), words.count > 1 {
            words.removeFirst()
        }
        let name = words.joined(separator: " ")
        return name.isEmpty ? plain : Ingredient(amount: shown, name: name)
    }

    /// "2", "1.5", "1/2", "½", "2½", "medio" → how it shows; nil when it isn't a number.
    private static func number(_ word: String) -> String? {
        if let spelled = wordNumbers[word.lowercased()] { return spelled }
        guard let firstChar = word.first, firstChar.isNumber || fractions.contains(firstChar) else { return nil }
        let allowed = CharacterSet(charactersIn: "0123456789./," + fractions)
        guard word.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        switch word {
        case "1/2": return "½"
        case "1/4": return "¼"
        case "3/4": return "¾"
        case "1/3": return "⅓"
        case "2/3": return "⅔"
        default: return word
        }
    }

    /// Words that say nothing about which ingredient it is.
    private static let filler: Set<String> = [
        "de", "del", "la", "el", "los", "las", "y", "en", "con", "al", "gusto", "of", "the", "and", "to", "taste",
        "fresh", "fresco", "fresca", "frescos", "frescas", "grande", "grandes", "mediano", "medianos", "mediana",
        "medianas", "chico", "chicos", "chica", "chicas", "pequeno", "pequenos", "small", "medium", "large",
        "cortado", "cortados", "cortada", "cortadas", "picado", "picados", "picada", "picadas", "chopped", "diced",
        "sliced", "minced", "trozo", "trozos", "maduro", "maduros", "madura", "maduras", "ripe", "pieces", "piece",
    ]

    /// Lowercased with no accents: "Plátano" and "platano" are the same.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// "zanahorias" finds "zanahoria", "limones" finds "limón".
    private static func forms(_ word: String) -> Set<String> {
        var out: Set<String> = [word]
        if word.count > 3, word.hasSuffix("s") { out.insert(String(word.dropLast())) }
        if word.count > 4, word.hasSuffix("es") { out.insert(String(word.dropLast(2))) }
        return out
    }

    private static func words(_ text: String) -> [String] {
        fold(text).split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    /// What goes in at this step, for its pills: "3 zanahorias", "cilantro". In the order
    /// they're listed, each once.
    static func used(in step: String, ingredients: [String]) -> [String] {
        let stepForms = words(step).reduce(into: Set<String>()) { $0.formUnion(forms($1)) }
        var out: [String] = []
        for line in ingredients {
            let ingredient = split(line)
            let original = ingredient.name.split(whereSeparator: { !$0.isLetter }).map(String.init)
            guard let hit = original.first(where: { word in
                let folded = fold(word)
                return folded.count >= 3 && !filler.contains(folded) && !forms(folded).isDisjoint(with: stepForms)
            }) else { continue }
            let pill: String
            if let amount = ingredient.amount, let lead = amount.first, lead.isNumber || fractions.contains(lead) {
                pill = "\(amount) \(hit)"
            } else {
                pill = hit
            }
            if !out.contains(pill) { out.append(pill) }
        }
        return out
    }
}
