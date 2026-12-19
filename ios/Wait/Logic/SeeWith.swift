import Foundation

/// "👥 See with…" in the Calendar (40.1–40.4): the friends and circles I picked, and
/// everything worked out on the phone. Friends' times never go to the AI, and circles
/// stay mine: nobody is told they're in one.
struct SeeWith: Equatable {
    var friendIds: [String] = []
    var circleIds: [String] = []

    var isEmpty: Bool { friendIds.isEmpty && circleIds.isEmpty }
    /// Picked through a circle: a group, so the New form may offer an occasion.
    var usesCircle: Bool { !circleIds.isEmpty }

    /// Everyone picked, friends first and then each circle's members, once each.
    /// `shown` share at least free and busy with me; `left` don't (40.4).
    func people(friends: [Friends.Friend], circles: [FriendCircle])
        -> (shown: [Friends.Friend], left: [Friends.Friend]) {
        var seen = Set<String>()
        var ids = friendIds.filter { seen.insert($0).inserted }
        for circle in circles where circle.deletedAt == nil && circleIds.contains(circle.id) {
            ids += circle.members.filter { seen.insert($0).inserted }
        }
        let byId = Dictionary(friends.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let all = ids.compactMap { byId[$0] }
        return (all.filter { $0.theirLevel != .none }, all.filter { $0.theirLevel == .none })
    }

    mutating func toggle(friend id: String) {
        if friendIds.contains(id) { friendIds.removeAll { $0 == id } } else { friendIds.append(id) }
    }

    mutating func toggle(circle id: String) {
        if circleIds.contains(id) { circleIds.removeAll { $0 == id } } else { circleIds.append(id) }
    }

    /// "✨ Both free" with one friend, "✨ All free" with two, "✨ Everyone free" with more.
    static func freeLabel(friends count: Int) -> String {
        switch count {
        case ...1: return "✨ Both free"
        case 2: return "✨ All free"
        default: return "✨ Everyone free"
        }
    }

    /// Under the time on the New form (40.3).
    static func formNote(friends count: Int) -> String {
        "From the spot you tapped · " + (count <= 1 ? "you’re both free" : "everyone’s free")
    }

    /// "Jordan isn't sharing, so they're left out." Nil when everyone shares.
    static func leftOutNote(_ names: [String]) -> String? {
        guard let last = names.last else { return nil }
        if names.count == 1 { return "\(last) isn’t sharing with you, so they’re left out." }
        let list = names.dropLast().joined(separator: ", ") + " and " + last
        return "\(list) aren’t sharing with you, so they’re left out."
    }

    /// The part of each block inside that day's shown hours (8 AM – 10 PM).
    static func onDay(_ blocks: [FreeTime.Block], day: Date, calendar: Calendar) -> [FreeTime.Block] {
        guard let open = calendar.date(bySettingHour: FreeTime.fromHour, minute: 0, second: 0, of: day),
              let close = calendar.date(bySettingHour: FreeTime.toHour, minute: 0, second: 0, of: day) else { return [] }
        return blocks.compactMap { block in
            let start = max(block.start, open), end = min(block.end, close)
            guard end > start else { return nil }
            var cut = block
            cut.start = start
            cut.end = end
            return cut
        }
    }

    /// The part of each block inside that day, midnight to midnight (the timeline scrolls
    /// through the whole day, 40.10).
    static func inDay(_ blocks: [FreeTime.Block], day: Date, calendar: Calendar) -> [FreeTime.Block] {
        let open = calendar.startOfDay(for: day)
        guard let close = calendar.date(byAdding: .day, value: 1, to: open) else { return [] }
        return blocks.compactMap { block in
            let start = max(block.start, open), end = min(block.end, close)
            guard end > start else { return nil }
            var cut = block
            cut.start = start
            cut.end = end
            return cut
        }
    }

    /// The first day ‹ › and swiping can reach: with 2 days showing, the last pair.
    static func clampedFirst(_ index: Int, showing count: Int) -> Int {
        min(max(index, 0), max(FreeTime.days - max(count, 1), 0))
    }

    /// When nobody is busy that day: an hour or more, from now on.
    static func freeBands(busy: [FreeTime.Block], day: Date, now: Date, calendar: Calendar) -> [FreeTime.Block] {
        FreeTime.free(busy: busy, now: now, calendar: calendar)
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    /// Days I can look at: today and the coming week (what friends share).
    static func days(from now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<FreeTime.days).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }
}
