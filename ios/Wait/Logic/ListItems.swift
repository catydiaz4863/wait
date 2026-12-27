import Foundation

/// The things on one list, with add-ons (48.5): ratings per person, tags, filters, search.
enum ListItems {
    /// Who "me" is in ratings: my account, or "me" before I sign in.
    static func myKey(account: String?) -> String { account ?? "me" }

    /// My ratings, under my account or from before I signed in.
    static func mine(_ ratings: [String: [String: Int]]?, me: String) -> [String: Int] {
        ratings?[me] ?? ratings?["me"] ?? [:]
    }

    /// Ratings after I set (or take off) one value. Votes are 👍 or nothing.
    static func rated(_ ratings: [String: [String: Int]]?, scale: RatingScale, value: Int?,
                      person: String) -> [String: [String: Int]]? {
        var all = ratings ?? [:]
        var mine = all[person] ?? [:]
        if let value, value > 0 {
            mine[scale.id] = min(value, scale.style.top)
        } else {
            mine[scale.id] = nil
        }
        all[person] = mine.isEmpty ? nil : mine
        return all.isEmpty ? nil : all
    }

    /// How many people gave it 👍 on any votes rating.
    static func votes(_ entry: ListEntry, scales: [RatingScale]) -> Int {
        let ids = Set(scales.filter { $0.style == .votes }.map(\.id))
        guard !ids.isEmpty else { return 0 }
        return (entry.ratings ?? [:]).values.filter { person in person.keys.contains { ids.contains($0) } }.count
    }

    /// Everyone's ratings, as a share of the top, averaged: for "Top rated". Votes don't count.
    static func score(_ entry: ListEntry, scales: [RatingScale]) -> Double? {
        let scored = scales.filter { $0.style != .votes }
        var parts: [Double] = []
        for person in (entry.ratings ?? [:]).values {
            for scale in scored {
                if let value = person[scale.id] { parts.append(Double(value) / Double(scale.style.top)) }
            }
        }
        return parts.isEmpty ? nil : parts.reduce(0, +) / Double(parts.count)
    }

    /// One line per person who rated: ("You", "⭐⭐⭐⭐ 💲💲 ❤️❤️"). Me first, then by name.
    static func lines(_ entry: ListEntry, scales: [RatingScale], me: String,
                      name: (String) -> String) -> [(who: String, text: String)] {
        let scored = scales.filter { $0.style != .votes }
        guard !scored.isEmpty else { return [] }
        let people = (entry.ratings ?? [:]).compactMap { key, values -> (who: String, text: String, isMe: Bool)? in
            let parts = scored.compactMap { scale in values[scale.id].map { scale.text($0) } }
            guard !parts.isEmpty else { return nil }
            let isMe = key == me || key == "me"
            return (isMe ? "You" : name(key), parts.joined(separator: " "), isMe)
        }
        return people.sorted { ($0.isMe ? 0 : 1, $0.who) < ($1.isMe ? 0 : 1, $1.who) }.map { ($0.who, $0.text) }
    }

    // MARK: Filters (48.5)

    enum Show: String, CaseIterable {
        case all, wantTo, done
    }

    enum Order: String, CaseIterable {
        /// mostDone: the +1 count (55.8). newest: last added first.
        case usual, topRated, mostVotes, mostDone, newest
    }

    /// What a list shows: matching the search, the done/want-to chip and every picked tag,
    /// in the picked order. "Usual" keeps the list's own order.
    /// `values`: own-field filter chips (53.5), field id → the values picked. Picks in one
    /// field are either-or ("Kindle" or "Hardcover"); across fields, both.
    static func filtered(_ entries: [ListEntry], query: String, show: Show, tags: Set<String>,
                         order: Order, scales: [RatingScale],
                         values: [String: Set<String>] = [:]) -> [ListEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let picked = Set(tags.map { $0.lowercased() })
        let kept = entries.filter { entry in
            switch show {
            case .all: break
            case .wantTo: if entry.isDone { return false }
            case .done: if !entry.isDone { return false }
            }
            if !picked.isEmpty {
                let mine = Set((entry.tags ?? []).map { $0.lowercased() })
                if !picked.isSubset(of: mine) { return false }
            }
            for (field, wanted) in values where !wanted.isEmpty {
                guard let value = entry.fieldValues?[field], wanted.contains(value) else { return false }
            }
            guard !q.isEmpty else { return true }
            return [entry.text, entry.note, entry.forWho, entry.place?.name, entry.place?.address, entry.location]
                .contains { ListSearch.matches($0, q) }
                || (entry.tags ?? []).contains { ListSearch.matches($0, q) }
                || (entry.fieldValues ?? [:]).values.contains { ListSearch.matches($0, q) }
        }
        switch order {
        case .usual:
            return kept
        case .topRated:
            let indexed = Array(kept.enumerated())
            return indexed.sorted {
                let a = score($0.element, scales: scales) ?? -1, b = score($1.element, scales: scales) ?? -1
                return a == b ? $0.offset < $1.offset : a > b
            }.map(\.element)
        case .mostVotes:
            let indexed = Array(kept.enumerated())
            return indexed.sorted {
                let a = votes($0.element, scales: scales), b = votes($1.element, scales: scales)
                return a == b ? $0.offset < $1.offset : a > b
            }.map(\.element)
        case .mostDone:
            let indexed = Array(kept.enumerated())
            return indexed.sorted {
                let a = $0.element.timesDone ?? 0, b = $1.element.timesDone ?? 0
                return a == b ? $0.offset < $1.offset : a > b
            }.map(\.element)
        case .newest:
            let indexed = Array(kept.enumerated())
            return indexed.sorted {
                let a = $0.element.createdAt, b = $1.element.createdAt
                return a == b ? $0.offset < $1.offset : a > b
            }.map(\.element)
        }
    }

    /// Every tag on the list, most used first.
    static func allTags(_ entries: [ListEntry]) -> [String] {
        var counts: [String: (name: String, count: Int)] = [:]
        for tag in entries.flatMap({ $0.tags ?? [] }) {
            let key = tag.lowercased()
            counts[key] = (counts[key]?.name ?? tag, (counts[key]?.count ?? 0) + 1)
        }
        return counts.values.sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }.map(\.name)
    }

    /// "date night, quick" → ["date night", "quick"], no repeats.
    static func tags(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == "#" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// "https://www.tiktok.com/@x/123" → "tiktok.com".
    static func host(_ link: String?) -> String? {
        guard let link = link?.trimmingCharacters(in: .whitespacesAndNewlines), !link.isEmpty else { return nil }
        let withScheme = link.contains("://") ? link : "https://" + link
        guard let host = URL(string: withScheme)?.host?.lowercased(), host.contains(".") else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// "TikTok" for tiktok.com and vm.tiktok.com; other sites by their host.
    static func siteName(_ host: String) -> String {
        let known: [(String, String)] = [("tiktok.com", "TikTok"), ("instagram.com", "Instagram"), ("youtube.com", "YouTube"),
                                         ("youtu.be", "YouTube"), ("facebook.com", "Facebook"), ("pinterest.com", "Pinterest"),
                                         ("pin.it", "Pinterest")]
        for (domain, name) in known where host == domain || host.hasSuffix("." + domain) { return name }
        return host
    }

    /// A note's words with each web address as just its site (the gray line, recipes):
    /// "From TikTok https://www.tiktok.com/t/ZP…" → "From TikTok". A site the note already
    /// names is dropped; otherwise it reads "Saved from TikTok".
    static func noteParts(_ note: String?) -> [(text: String, url: URL?)] {
        guard let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return [] }
        let words = note.split(whereSeparator: \.isWhitespace).map(String.init)
        let isLink = { (word: String) in word.contains("://") || word.lowercased().hasPrefix("www.") }
        let plain = words.filter { !isLink($0) }.joined(separator: " ").lowercased()
        var parts: [(text: String, url: URL?)] = []
        for word in words {
            if isLink(word), let host = host(word), let url = url(word) {
                let name = siteName(host)
                parts.append((plain.contains(name.lowercased()) ? "" : name, url))
            } else {
                parts.append((word, nil))
            }
        }
        return parts.filter { !$0.text.isEmpty || $0.url != nil }
    }

    /// The same note as one line of plain words, for the gray line under a thing.
    static func shortNote(_ note: String?) -> String? {
        let words = noteParts(note).map(\.text).filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// A link I can open, adding https:// when it's missing.
    static func url(_ link: String?) -> URL? {
        guard host(link) != nil, let link = link?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return URL(string: link.contains("://") ? link : "https://" + link)
    }

    /// Something pasted that's only a link (51.12): "https://…", "www.…" or
    /// "tiktok.com/@x/123". "Dr.Pepper" or "Mr. Smith" are names, not links.
    static func pastedLink(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace),
              trimmed.contains("://") || trimmed.lowercased().hasPrefix("www.") || trimmed.contains("/")
        else { return nil }
        return url(trimmed)
    }

    /// Where a thing is (51.4, 51.13): "📍 the truck behind Shell", "📍 210 Main St", or,
    /// when I named it myself, "📍 Marlowe's · 210 Main St". Nil when it has no place.
    static func whereLine(_ entry: ListEntry) -> String? {
        if let place = entry.place {
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let kind = place.category.flatMap { $0.isEmpty ? nil : $0.capitalized }
            let renamed = !name.isEmpty && name.lowercased() != entry.text.lowercased()
            let parts = [renamed ? name : nil, place.address.isEmpty ? kind : place.address].compactMap { $0 }
            return parts.isEmpty ? nil : "📍 " + parts.joined(separator: " · ")
        }
        guard let location = entry.location?.trimmingCharacters(in: .whitespacesAndNewlines),
              !location.isEmpty else { return nil }
        return "📍 \(location)"
    }

    /// "Eggs × 2".
    static func title(_ entry: ListEntry, quantity: Bool) -> String {
        guard quantity, let count = entry.quantity, count > 1 else { return entry.text }
        return "\(entry.text) × \(count)"
    }

    /// A thing's own-field values in its quiet line (53.5): "Susanna Clarke · Kindle".
    static func ownLine(_ entry: ListEntry, fields: [OwnField]) -> [String] {
        fields.compactMap { $0.display(entry.fieldValues?[$0.id]) }
    }

    /// Own-field values to save: empty ones dropped, values of fields not shown kept.
    static func merged(_ old: [String: String]?, _ typed: [String: String], fields: [OwnField]) -> [String: String]? {
        var all = old ?? [:]
        for field in fields {
            let value = (typed[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            all[field.id] = value.isEmpty ? nil : value
        }
        return all.isEmpty ? nil : all
    }

    // MARK: Shared ratings (54)

    /// "⭐ 4.3 from 6": the first rating (not votes or yes / no), averaged over everyone.
    struct Average: Equatable {
        let scale: RatingScale
        let value: Double
        /// Who rated it: me first, then the rest.
        let people: [String]

        /// "⭐ 4.3", "😂 2", "7.5/10".
        var text: String {
            let rounded = (value * 10).rounded() / 10
            let number = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
            if let icon = scale.icon { return "\(icon) \(number)" }
            return "\(number)/\(scale.style.top)"
        }
    }

    static func average(_ entry: ListEntry, scales: [RatingScale], me: String) -> Average? {
        guard let scale = scales.first(where: { $0.style != .votes && $0.style != .yesNo }) else { return nil }
        let rated = (entry.ratings ?? [:]).compactMap { person, values in values[scale.id].map { (person, $0) } }
        guard !rated.isEmpty else { return nil }
        let value = Double(rated.map(\.1).reduce(0, +)) / Double(rated.count)
        let people = rated.map(\.0).sorted { a, b in
            let mineA = a == me || a == "me", mineB = b == me || b == "me"
            return mineA != mineB ? mineA : a < b
        }
        return Average(scale: scale, value: value, people: people)
    }
}
