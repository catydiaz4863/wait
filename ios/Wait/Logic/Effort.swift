import Foundation

/// Which classes take more than planned, learned from how deadlines went: finished
/// late, or their work sessions kept getting pushed. Kind, never a grade: it only
/// ever offers to give a class more time, and I decide. Pure logic, unit-tested.
///
/// - Deadline titles start with the class ("Pharm: Ch. 12 quiz"), so that's the class.
/// - 2+ rough ones, and at least half of that class's recent deadlines: a Home card,
///   "Pharm tends to run long. Give it more time?". Remember it saves a memory the chat
///   uses to book one more session for that class.
/// - A class I (or the chat) remembered as hard gets one more nudge, 2 days before.
enum Effort {
    static let lookBackDays = 120
    static let roughToNotice = 2
    /// Moves of a deadline's sessions that make it a rough one.
    static let sessionMovesToCount = 2
    private static let hardWords = [
        "extra time", "longer", "hard", "difficult", "struggl", "tough", "difícil", "dificil", "más tiempo",
    ]

    /// "Pharm: Ch. 12 quiz" → "Pharm"; "Work on: Pharm: Ch. 12 quiz" → "Pharm". Nil without one.
    static func course(of item: Item) -> String? {
        var title = item.title.trimmingCharacters(in: .whitespaces)
        let prefix = "Work on: "
        if title.hasPrefix(prefix) { title.removeFirst(prefix.count) }
        guard let colon = title.firstIndex(of: ":") else { return nil }
        let name = title[..<colon].trimmingCharacters(in: .whitespaces)
        guard (2...30).contains(name.count), name.contains(where: \.isLetter) else { return nil }
        return name
    }

    /// For each class: how many recent deadlines were rough, out of how many.
    static func record(items: [Item], moves: [String: Int], now: Date, calendar: Calendar)
        -> [String: (rough: Int, total: Int)] {
        let since = calendar.date(byAdding: .day, value: -lookBackDays, to: now) ?? now
        var out: [String: (rough: Int, total: Int)] = [:]
        var names: [String: String] = [:]
        for deadline in items where deadline.sessionFor == nil && deadline.deletedAt == nil {
            guard let due = deadline.dueAt, due >= since, due <= now, deadline.status != .dropped,
                  let course = course(of: deadline) else { continue }
            let key = Visits.simplified(course)
            let name = names[key] ?? course
            names[key] = name
            let late: Bool
            if deadline.status == .done {
                late = (deadline.completedAt ?? due) > due.addingTimeInterval(5 * 60)
            } else {
                late = true  // past due and still open
            }
            let sessionMoves = items.filter { $0.sessionFor == deadline.id }.reduce(0) { $0 + (moves[$1.id] ?? 0) }
            let rough = late || sessionMoves >= sessionMovesToCount
            var entry = out[name] ?? (0, 0)
            entry.total += 1
            if rough { entry.rough += 1 }
            out[name] = entry
        }
        return out
    }

    /// Whether I already know this class takes longer ("Pharmacology needs extra time").
    static func isHard(_ course: String, memories: [Memory]) -> Bool {
        memories.contains { memory in
            guard memory.deletedAt == nil else { return false }
            let text = memory.text.lowercased()
            return mentions(course, in: text) && hardWords.contains { text.contains($0) }
        }
    }

    /// "Pharm" is mentioned by "Pharmacology" and the other way around.
    static func mentions(_ course: String, in text: String) -> Bool {
        let key = Visits.simplified(course)
        guard key.count >= 3 else { return false }
        return text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { word in
            let word = Visits.simplified(String(word))
            return word.count >= 3 && (word.hasPrefix(key) || key.hasPrefix(word) && word.count >= 4)
        }
    }

    /// The Home card for a class that keeps running long (and isn't known as hard yet).
    static func insights(items: [Item], moves: [String: Int], memories: [Memory], now: Date,
                         calendar: Calendar) -> [Patterns.Insight] {
        record(items: items, moves: moves, now: now, calendar: calendar)
            .filter { course, record in
                record.rough >= roughToNotice && record.rough * 2 >= record.total
                    && !isHard(course, memories: memories)
            }
            .sorted { $0.value.rough != $1.value.rough ? $0.value.rough > $1.value.rough : $0.key < $1.key }
            .map { course, record in
                Patterns.Insight(
                    id: "hardclass-\(Visits.simplified(course))-\(record.rough)",
                    kind: .learned(
                        memory: "\(course) takes longer than planned: give it extra time (one more work session, started earlier)",
                        repeatItem: nil, every: nil),
                    title: "\(course) tends to run long",
                    message: "\(record.rough) of your last \(record.total) \(course) deadlines ran late or got pushed. "
                        + "Totally normal for a hard class. Want wait. to give \(course) more time from now on?",
                    systemImage: "graduationcap")
            }
    }
}
