import Foundation

/// Picking what a list is for (50.5): what will happen, said before anything changes.
enum ListPurpose {
    /// "✓ Your 7 checked things show under “Done”", "⭐ Ratings can be turned on", "🗑 Nothing is deleted".
    static func changes(_ list: ItemList, to purpose: ItemList.Purpose, done: Int, hasClaims: Bool) -> [String] {
        var lines: [String] = []
        let was = list.type
        let things = done == 1 ? "1 checked thing" : "\(done) checked things"
        if purpose.style == .keep {
            if done > 0 && was != .keep {
                lines.append("✓ Your \(things) show under “Done”")
            } else {
                lines.append("✓ What you finish stays, under “Done”")
            }
        } else if done > 0 && was == .keep {
            lines.append("✓ Checked things go away (the \(done) done now are tucked under “\(done) checked off”, not deleted)")
        } else {
            lines.append("✓ Checked things go away (tucked under “checked off”, not deleted)")
        }

        switch purpose {
        case .get: lines.append("🔢 Quantity and 🙋 Who's getting it can be turned on")
        case .todo: lines.append("📅 Plan it can be turned on")
        case .keep: lines.append("⭐ Ratings can be turned on")
        }

        // On now, not offered there: kept, just hidden.
        let had = list.features
        var hidden = ListAddOns.AddOn.allCases.filter { had.has($0) && !purpose.offers.contains($0) }
        if hasClaims, purpose != .get, !hidden.contains(.claims) { hidden.append(.claims) }
        if !hidden.isEmpty {
            let names = hidden.map { "\($0.emoji) \($0.title(for: list.purpose))" }
            lines.append("💤 Hidden, not lost: \(names.joined(separator: ", "))")
        }
        lines.append("🗑 Nothing is deleted")
        return lines
    }

    /// The add-ons to start step 2 with: what's on now that the purpose offers, plus what
    /// the list already uses (50.6). An old list starts with only what it uses.
    static func startingAddOns(_ list: ItemList, entries: [ListEntry], for purpose: ItemList.Purpose)
        -> (addOns: ListAddOns, why: [ListAddOns.AddOn: String]) {
        let used = ListAddOns.used(by: entries, in: list, for: purpose)
        guard let current = list.addOns else { return used }
        var picked = current.masked(for: purpose)
        for addOn in purpose.offers where used.addOns.has(addOn) && !picked.has(addOn) {
            picked.set(addOn, true)
            if addOn == .ratings { picked.ratings = used.addOns.ratings }
        }
        return (picked, used.why)
    }

    /// "Angel set this to 🛒 To get", for a week after someone else on a shared list picks.
    static func setByLine(_ list: ItemList, me: String, name: (String) -> String?, now: Date) -> String? {
        guard let purpose = list.purpose, let by = list.purposeBy, by != me, by != "me",
              let at = list.purposeAt, now.timeIntervalSince(at) < 7 * 86_400,
              let who = name(by) else { return nil }
        return "\(who) set this to \(purpose.emoji) \(purpose.title)"
    }
}
