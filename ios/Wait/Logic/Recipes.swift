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
}
