import Foundation

/// 💲 Price on a list (59): typed prices add up, an optional budget that stays on this
/// phone, and on gift lists "Still just ideas for: Mom, Leo". Pure, unit-tested.
/// Prices are kept in cents so totals never drift.
enum ListPrices {
    /// "$24", "24.50", "1,200", "$ 9.99" → cents. Nil for anything that isn't a price.
    static func parse(_ text: String) -> Int? {
        let kept = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard !kept.isEmpty else { return nil }
        // "1,200" is a thousand; "9,99" (a comma for cents) is nine ninety-nine.
        var plain = kept
        if let comma = plain.lastIndex(of: ","), !plain.contains("."),
           plain.distance(from: comma, to: plain.endIndex) == 3 {
            plain.replaceSubrange(comma...comma, with: ".")
        }
        plain = plain.replacingOccurrences(of: ",", with: "")
        guard let value = Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX")), value >= 0,
              value < 10_000_000 else { return nil }
        return NSDecimalNumber(decimal: value * 100).rounding(accordingToBehavior: nil).intValue
    }

    /// "$24", "$24.50": whole amounts without cents.
    static func text(_ cents: Int, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.maximumFractionDigits = cents % 100 == 0 ? 0 : 2
        formatter.minimumFractionDigits = cents % 100 == 0 ? 0 : 2
        return formatter.string(from: NSNumber(value: Double(cents) / 100)) ?? "$\(cents / 100)"
    }

    struct Total: Equatable {
        /// What people typed.
        var typed = 0
        /// ✨ Guesses for things with no typed price (59.5).
        var guessed = 0
        /// Things with a typed price.
        var priced = 0
        /// Things with no price at all.
        var missing = 0
        var all: Int { typed + guessed }
    }

    /// What's on the list now: a list that clears what's done doesn't count what was got.
    static func total(_ entries: [ListEntry], keepsDone: Bool) -> Total {
        var total = Total()
        for entry in entries where entry.deletedAt == nil && (keepsDone || !entry.isDone) {
            if let price = entry.price {
                total.typed += price
                total.priced += 1
            } else if let guess = entry.priceGuess {
                total.guessed += guess
            } else {
                total.missing += 1
            }
        }
        return total
    }

    /// "Still just ideas for: Mom, Leo": people whose gifts are all still in the first stage.
    static func stillIdeas(_ entries: [ListEntry], stages: [ListStage]) -> [String] {
        guard let first = stages.first else { return [] }
        var byPerson: [String: (name: String, onlyFirst: Bool)] = [:]
        var order: [String] = []
        for entry in entries where entry.deletedAt == nil {
            guard let who = entry.forWho?.trimmingCharacters(in: .whitespacesAndNewlines), !who.isEmpty else { continue }
            let key = who.lowercased()
            let atFirst = ListStages.current(entry, in: stages)?.id == first.id
            if let had = byPerson[key] {
                byPerson[key] = (had.name, had.onlyFirst && atFirst)
            } else {
                byPerson[key] = (who, atFirst)
                order.append(key)
            }
        }
        return order.compactMap { byPerson[$0]?.onlyFirst == true ? byPerson[$0]?.name : nil }
    }
}

/// The budget for a list (59.1): kept on this phone only, so people it's shared with never see it.
enum ListBudget {
    private static func key(_ listId: String) -> String { "listBudget.\(listId)" }

    static func cents(for listId: String, _ defaults: UserDefaults = .standard) -> Int? {
        let value = defaults.integer(forKey: key(listId))
        return value > 0 ? value : nil
    }

    static func set(_ cents: Int?, for listId: String, _ defaults: UserDefaults = .standard) {
        if let cents, cents > 0 { defaults.set(cents, forKey: key(listId)) } else { defaults.removeObject(forKey: key(listId)) }
    }
}

/// ✨ Estimate the rest (59.5): only with AI on, only when tapped. Sends just the names
/// (and how many) of things with no price; the guesses come back gray with a ~.
@MainActor
enum ListEstimate {
    struct Guess: Decodable, Equatable { let ref: String; let cents: Int }

    /// What gets sent: things still open with no typed price and no guess yet, at most 60.
    static func toAsk(_ entries: [ListEntry], keepsDone: Bool) -> [ListEntry] {
        Array(entries.filter { $0.deletedAt == nil && (keepsDone || !$0.isDone) && $0.price == nil && $0.priceGuess == nil }
            .prefix(60))
    }

    static func body(_ entries: [ListEntry], currency: String = Locale.current.currency?.identifier ?? "USD") -> [String: Any] {
        let things: [[String: Any]] = entries.enumerated().map { index, entry in
            var thing: [String: Any] = ["ref": "e\(index + 1)", "text": String(entry.text.prefix(120))]
            if let quantity = entry.quantity, quantity > 1 { thing["quantity"] = min(quantity, 99) }
            return thing
        }
        return ["things": things, "currency": currency.count == 3 ? currency.uppercased() : "USD"]
    }

    /// Guesses matched back to things by their place in what was sent.
    static func apply(_ guesses: [Guess], to asked: [ListEntry]) -> [ListEntry] {
        guesses.compactMap { guess in
            guard guess.ref.hasPrefix("e"), let n = Int(guess.ref.dropFirst()), asked.indices.contains(n - 1) else { return nil }
            var changed = asked[n - 1]
            changed.priceGuess = guess.cents
            return changed
        }
    }

    enum Failure: Error { case offline, limit, failed }

    static func fetch(_ asked: [ListEntry]) async -> Result<[Guess], Failure> {
        guard let config = SyncService.shared.config,
              let data = try? JSONSerialization.data(withJSONObject: body(asked)) else { return .failure(.offline) }
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/estimate"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        guard let (reply, response) = try? await URLSession.shared.upload(for: request, from: data) else { return .failure(.offline) }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            struct Answer: Decodable { let guesses: [Guess] }
            guard let answer = try? JSONDecoder().decode(Answer.self, from: reply) else { return .failure(.failed) }
            return .success(answer.guesses)
        case 429: return .failure(.limit)
        default: return .failure(.failed)
        }
    }
}
