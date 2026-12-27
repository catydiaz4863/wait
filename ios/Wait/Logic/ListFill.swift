import Foundation

/// The chat fills lists (60): what a list's add-ons look like to the chat, and putting
/// what it sends back into the add-ons that list really has on. Anything else goes in
/// the note; an add-on is never turned on by the chat. Pure, unit-tested.
enum ListFill {
    /// "price", "for who", "stages: Idea, Bought, Given", "Format (one of: Kindle, Hardcover)".
    static func fields(_ features: ListAddOns) -> [String] {
        var out: [String] = []
        if features.price { out.append("price") }
        if features.forWho { out.append("for who") }
        if features.link { out.append("link") }
        if features.quantity { out.append("how many") }
        if features.tags { out.append("tags") }
        if let stages = features.liveStages { out.append("stages: " + stages.map(\.spoken).joined(separator: ", ")) }
        if features.recipe { out.append("recipe (ingredients, steps, minutes, serves)") }
        for field in features.liveOwn.prefix(10) {
            switch field.kind {
            case .pickOne: out.append("\(field.name) (one of: \(field.choices.joined(separator: ", ")))")
            case .yesNo: out.append("\(field.name) (yes or no)")
            case .date: out.append("\(field.name) (a date, YYYY-MM-DD)")
            case .number: out.append("\(field.name) (a number)")
            case .money: out.append("\(field.name) (an amount)")
            case .text: out.append("\(field.name) (text)")
            }
        }
        return out.map { String($0.prefix(160)) }
    }

    /// What a thing's add-ons hold now: "for Maya · $24 · Idea".
    static func details(_ entry: ListEntry, features: ListAddOns) -> String {
        var parts: [String] = []
        if features.forWho, let who = entry.forWho, !who.isEmpty { parts.append("for \(who)") }
        if features.price {
            if let price = entry.price { parts.append(ListPrices.text(price)) }
            else if let guess = entry.priceGuess { parts.append("~" + ListPrices.text(guess)) }
        }
        if features.quantity, let quantity = entry.quantity, quantity > 1 { parts.append("× \(quantity)") }
        if let stages = features.liveStages, let stage = ListStages.current(entry, in: stages) { parts.append(stage.spoken) }
        parts += ListItems.ownLine(entry, fields: features.liveOwn)
        if features.tags, let tags = entry.tags, !tags.isEmpty { parts.append(tags.map { "#\($0)" }.joined(separator: " ")) }
        if features.recipe, let count = entry.ingredients?.count, count > 0 { parts.append("\(count) ingredients") }
        return String(parts.joined(separator: " · ").prefix(200))
    }

    /// Puts what the chat sent into the add-ons this list has on; the rest goes in the note.
    static func apply(_ action: ListAction, to entry: inout ListEntry, features: ListAddOns, now: Date) {
        var extra: [String] = []

        if action.price > 0, action.price < 100_000 {
            let cents = Int((action.price * 100).rounded())
            if features.price {
                entry.price = cents
                entry.priceGuess = nil  // a real price replaces a ✨ guess
            } else {
                extra.append(ListPrices.text(cents))
            }
        }
        let who = action.forWho.trimmingCharacters(in: .whitespacesAndNewlines)
        if !who.isEmpty {
            if features.forWho {
                if entry.forWho != who { entry.forAccount = nil }
                entry.forWho = who
            } else {
                extra.append("for \(who)")
            }
        }
        let link = action.link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = ListItems.url(link), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            // A link always goes in the link (shown as "🔗 tiktok.com"), never pasted into the note.
            entry.link = url.absoluteString
        }
        if action.quantity > 1 {
            let quantity = min(action.quantity, 99)
            if features.quantity { entry.quantity = quantity } else { extra.append("× \(quantity)") }
        }
        if features.tags, !action.tags.isEmpty {
            let typed = ListItems.tags(from: action.tags.joined(separator: ","))
            var seen = Set((entry.tags ?? []).map { $0.lowercased() })
            let merged = (entry.tags ?? []) + typed.filter { seen.insert($0.lowercased()).inserted }
            entry.tags = merged.isEmpty ? nil : Array(merged.prefix(12))
        }
        let stageName = action.stage.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !stageName.isEmpty, let stages = features.liveStages,
           let stage = stages.first(where: { $0.spoken.lowercased() == stageName || $0.label.lowercased() == stageName }) {
            entry.stage = stage.id
            if stage.finished != entry.isDone {
                entry.isDone = stage.finished
                entry.doneAt = stage.finished ? now : nil
            }
        }

        var values = entry.fieldValues ?? [:]
        for sent in action.fields {
            let name = sent.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let raw = sent.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !raw.isEmpty else { continue }
            if let field = features.liveOwn.first(where: { $0.name.lowercased() == name.lowercased() }) {
                if let value = value(raw, for: field) { values[field.id] = value }
                else if field.kind == .yesNo { values[field.id] = nil }
            } else {
                extra.append("\(name): \(raw)")
            }
        }
        if values != (entry.fieldValues ?? [:]) { entry.fieldValues = values.isEmpty ? nil : values }

        let ingredients = action.ingredients.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let steps = action.steps.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if features.recipe {
            if !ingredients.isEmpty { entry.ingredients = Array(ingredients.prefix(60)) }
            if !steps.isEmpty { entry.steps = Array(steps.prefix(40)) }
            if action.minutes > 0 { entry.minutes = min(action.minutes, 48 * 60) }
            if action.serves > 0 { entry.serves = min(action.serves, 100) }
        } else if !ingredients.isEmpty {
            extra.append(ingredients.prefix(20).joined(separator: ", "))
        }

        if !extra.isEmpty {
            let note = ([entry.note ?? ""] + extra).filter { !$0.isEmpty }.joined(separator: " · ")
            entry.note = String(note.prefix(500))
        }
    }

    /// A value the field can hold, or nil: one of its choices, a number, a day.
    static func value(_ raw: String, for field: OwnField) -> String? {
        switch field.kind {
        case .text:
            return String(raw.prefix(200))
        case .pickOne:
            return field.choices.first { $0.lowercased() == raw.lowercased() }
        case .number, .money:
            let plain = raw.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
                .trimmingCharacters(in: .whitespaces)
            return Double(plain) == nil ? nil : plain
        case .yesNo:
            return ["yes", "y", "true", "sí", "si"].contains(raw.lowercased()) ? OwnField.yes : nil
        case .date:
            return raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil ? nil : raw
        }
    }

    /// The chat card's line for one change (60): "for Maya · $24 · 🔗 etsy.com · Idea",
    /// or for an update, what changed: "→ Bought · $90".
    static func summary(_ change: ListChange) -> String {
        let features = change.list.features
        guard let before = change.before, change.kind == .updated else {
            var parts = [details(change.after, features: features)]
            if features.recipe {
                // A recipe says what's in it: "6 ingredients · 3 steps · ⏱ 3 hr · 🍽 Serves 6".
                parts = [Recipes.chips(change.after).filter { !$0.hasPrefix("🔗") }.joined(separator: " · ")]
                if let steps = change.after.steps?.count, steps > 0 { parts.insert("\(steps) steps", at: 0) }
                if let count = change.after.ingredients?.count, count > 0 { parts.insert("\(count) ingredients", at: 0) }
            }
            if features.link, let host = ListItems.host(change.after.link) { parts.append("🔗 \(host)") }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        var parts: [String] = []
        if let stages = features.liveStages,
           let now = ListStages.current(change.after, in: stages), now != ListStages.current(before, in: stages) {
            parts.append("→ \(now.spoken)")
        }
        if change.after.price != before.price, let price = change.after.price {
            parts.append(ListPrices.text(price) + (before.price.map { " (was \(ListPrices.text($0)))" } ?? ""))
        }
        if change.after.forWho != before.forWho, let who = change.after.forWho { parts.append("for \(who)") }
        let own = ListItems.ownLine(change.after, fields: features.liveOwn)
        let had = Set(ListItems.ownLine(before, fields: features.liveOwn))
        parts += own.filter { !had.contains($0) }
        if change.after.ingredients != before.ingredients, let count = change.after.ingredients?.count { parts.append("\(count) ingredients") }
        if change.after.text != before.text { parts.append("was \(before.text)") }
        if parts.isEmpty, change.after.note != before.note { parts.append("note updated") }
        return parts.joined(separator: " · ")
    }
}
