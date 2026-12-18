import Foundation

/// "Remind Angel to call the landlord": a to-do sent to a friend (backend/src/asks.ts).
/// It's theirs, not mine: nothing goes on my calendar. They pick, per friend, whether
/// it goes straight on their list or comes as an ask.
struct FriendAsk: Codable, Equatable, Identifiable {
    enum State: String, Codable {
        /// Waiting for Add it / No thanks.
        case asked
        /// On their list.
        case added
        case declined, done
        /// They'd accepted it, then dropped it.
        case removed
        /// I (the sender) dropped it: off their list too.
        case cancelled
    }

    /// 👋 nudges per ask, in all (backend MAX_NUDGES).
    static let maxNudges = 3

    let id: String
    /// The other person: who sent it (to me) or who it's for (from me).
    let person: String
    let name: String
    let title: String
    let startsAt: String?
    let precision: String
    var state: State
    /// 👋 nudges I've sent about it (from me only).
    var nudges: Int? = nil
    /// When I asked.
    var createdAt: String? = nil

    var nudgesLeft: Int { max(0, Self.maxNudges - (nudges ?? 0)) }

    /// What a 👋 says, exactly as they get it (backend nudgeText).
    func nudgeText(just: Bool) -> String {
        if just { return "👋" }
        return state == .asked ? "Did you see my request: \(title)?" : "Any news on: \(title)?"
    }

    var start: Date? { startsAt.flatMap(FriendAsk.parseDate) }

    var isOpen: Bool { state == .asked || state == .added }

    /// "On his list", "Waiting", "Done ✓"… for the sender.
    var stateText: String {
        switch state {
        case .asked: return "Waiting"
        case .added: return "On their list"
        case .declined: return "Said no"
        case .done: return "Done ✓"
        case .removed: return "Dropped"
        case .cancelled: return "You dropped it"
        }
    }

    /// "Tomorrow · 5:00 PM", "Saturday", or nil.
    func whenText(now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let start else { return nil }
        let day: String
        if calendar.isDate(start, inSameDayAs: now) {
            day = "Today"
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(start, inSameDayAs: tomorrow) {
            day = "Tomorrow"
        } else {
            day = start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        }
        guard precision == "exact" else { return day }
        return "\(day) · \(start.formatted(date: .omitted, time: .shortened))"
    }

    nonisolated static func parseDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    nonisolated static func wireDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

/// From the chat: what to send, before I tap Send. The item's id becomes the ask's id
/// (so sending twice is one ask), and the to-do's id on their phone.
struct FriendAskDraft: Equatable, Identifiable {
    /// As I said it: "angel".
    let friendName: String
    let item: Item

    var id: String { item.id }

    /// What the backend gets.
    func wire(to friendId: String) -> [String: String] {
        var body = ["id": item.id, "to": friendId, "title": item.title, "precision": "none"]
        if let start = item.startAt, item.timePrecision != .none {
            body["startsAt"] = FriendAsk.wireDate(start)
            body["precision"] = item.timePrecision == .exact ? "exact" : "day"
        }
        return body
    }
}

/// Keeping asks sent to me in step with my list. Pure, so it's testable.
enum AskSync {
    enum Step: Equatable {
        /// Put it on my list (it's "added", and not there yet).
        case make(Item)
        /// Tell the sender: "done" (checked off) or "removed" (deleted or dropped).
        case answer(id: String, answer: String)
        /// The sender dropped it: take it off my list (if I haven't done it).
        case remove(id: String)
    }

    /// - made: asks I've already put on my list once, so a deleted one isn't put back.
    static func steps(toMe: [FriendAsk], items: [Item], made: Set<String>) -> [Step] {
        var steps: [Step] = []
        for ask in toMe where ask.state == .cancelled {
            if let item = items.first(where: { $0.id == ask.id }), item.status == .open || item.status == .waiting {
                steps.append(.remove(id: ask.id))
            }
        }
        for ask in toMe where ask.state == .added {
            if let item = items.first(where: { $0.id == ask.id }) {
                switch item.status {
                case .done: steps.append(.answer(id: ask.id, answer: "done"))
                case .dropped: steps.append(.answer(id: ask.id, answer: "removed"))
                case .open, .waiting: break
                }
            } else if made.contains(ask.id) {
                steps.append(.answer(id: ask.id, answer: "removed"))
            } else {
                steps.append(.make(item(for: ask)))
            }
        }
        return steps
    }

    /// The to-do on my list: theirs to ask, mine to do. "From Cat" in its note.
    static func item(for ask: FriendAsk) -> Item {
        var item = Item(title: ask.title)
        item.id = ask.id
        item.kind = .task
        if let start = ask.start {
            item.startAt = start
            item.timePrecision = ask.precision == "exact" ? .exact : .day
        }
        item.note = "From \(ask.name)"
        return item
    }
}
