import Foundation
import Observation
import UIKit

/// One message in the "Tell me anything" chat.
struct ChatMessage: Identifiable {
    enum Kind {
        /// What I said, typed or spoken, maybe with images.
        case mine(text: String, images: [UIImage])
        /// What wait. did and/or answered. `undone` after I tap Undo.
        case reply(CaptureResult, undone: Bool)
        /// Something went wrong; I can resend what I said.
        case failed(String, retry: PendingSend?)
        /// A plain line from wait. ("Opened it for you to fill in.")
        case note(String)
        /// "What should I do now?", answered on the phone. See ChatFocus.
        case focus(FocusAsk)
    }

    let id = UUID()
    var kind: Kind
}

/// What to (re)send: the words and the shrunk images.
struct PendingSend {
    var text: String
    var images: [CaptureImage]
    /// 🎬 A saved video, already read on the phone (so a resend doesn't read it again).
    var video: CaptureService.SharedVideo? = nil
}

/// The chat, kept while the app runs so closing the sheet doesn't lose it.
/// Starts fresh after a couple of quiet hours.
@MainActor
@Observable
final class ChatSession {
    static let shared = ChatSession()

    private(set) var messages: [ChatMessage] = []
    /// Messages sent that wait. is still answering (see ReplyWatch: it keeps going if I leave).
    var replying = 0
    @ObservationIgnored private var lastActivity = Date.distantPast

    private static let staleAfter: TimeInterval = 2 * 60 * 60
    /// How many earlier exchanges go along, so a back-and-forth holds together.
    static let turnsSent = 8
    /// Exchanges older than the last few are shortened to this many characters.
    static let olderReplyLength = 200
    /// A long paste goes along whole only while it's the latest thing I said; after that
    /// it's shortened, so it isn't paid for again with every follow-up.
    static let olderSaidLength = 1500

    nonisolated init() {}

    func startFreshIfStale(now: Date = Date()) {
        if now.timeIntervalSince(lastActivity) > Self.staleAfter { messages.removeAll() }
    }

    func clear() {
        messages.removeAll()
    }

    @discardableResult
    func append(_ kind: ChatMessage.Kind) -> UUID {
        let message = ChatMessage(kind: kind)
        messages.append(message)
        lastActivity = Date()
        return message.id
    }

    /// Puts better words in a message of mine (the written-down recording replacing
    /// the quick preview).
    func setText(_ id: UUID, _ text: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }),
              case .mine(_, let images) = messages[index].kind else { return }
        messages[index].kind = .mine(text: text, images: images)
    }

    func remove(_ id: UUID) {
        messages.removeAll { $0.id == id }
    }

    /// "Something else", "I'm low on energy": the answer changes in place.
    func setFocus(_ id: UUID, _ ask: FocusAsk) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].kind = .focus(ask)
        lastActivity = Date()
    }

    /// The latest "What should I do now?" answer: the only one that stays live.
    var lastFocusId: UUID? {
        messages.last { if case .focus = $0.kind { return true } else { return false } }?.id
    }

    /// "Help me choose": two that fit, to tap one (31.3).
    func askChoose() {
        append(.mine(text: FocusAsk.chooseQuestion, images: []))
        append(.focus(FocusAsk(choosing: true)))
    }

    /// Asks "What should I do now?" and answers it.
    func askFocus() {
        append(.mine(text: FocusAsk.question, images: []))
        append(.focus(FocusAsk()))
    }

    func markUndone(_ id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }),
              case .reply(let result, _) = messages[index].kind else { return }
        messages[index].kind = .reply(result, undone: true)
    }

    /// The last few exchanges, for the backend to understand follow-ups.
    var history: [CaptureService.Turn] {
        var turns: [CaptureService.Turn] = []
        var said: String?
        for message in messages {
            switch message.kind {
            case .mine(let text, let images):
                said = text.isEmpty && !images.isEmpty ? "(shared an image)" : text
            case .reply(let result, let undone):
                if let saidText = said {
                    turns.append(CaptureService.Turn(said: saidText, replied: Self.describe(result, undone: undone)))
                }
                said = nil
            case .failed, .note, .focus:
                said = nil
            }
        }
        return Self.trimmed(turns)
    }

    /// The last `turnsSent` exchanges; replies of all but the latest 3 shortened, and
    /// what I said in all but the latest one.
    static func trimmed(_ turns: [CaptureService.Turn]) -> [CaptureService.Turn] {
        let kept = Array(turns.suffix(turnsSent))
        return kept.enumerated().map { index, turn in
            var said = turn.said
            var replied = turn.replied
            if index < kept.count - 1, said.count > olderSaidLength { said = String(said.prefix(olderSaidLength)) + "…" }
            if index < kept.count - 3, replied.count > olderReplyLength { replied = String(replied.prefix(olderReplyLength)) + "…" }
            return CaptureService.Turn(said: said, replied: replied)
        }
    }

    /// The latest reply: the only one whose Add these and choices stay live.
    var lastReplyId: UUID? {
        messages.last { if case .reply = $0.kind { return true } else { return false } }?.id
    }

    /// Add these: the proposal becomes a normal reply (with Undo).
    func accept(_ id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }),
              case .reply(var result, let undone) = messages[index].kind else { return }
        result.proposal = false
        result.choices = []
        messages[index].kind = .reply(result, undone: undone)
        lastActivity = Date()
    }

    /// What wait. "said" in a turn, in words.
    static func describe(_ result: CaptureResult, undone: Bool) -> String {
        var parts: [String] = []
        if result.proposal {
            if let answer = result.answer { parts.append(answer) }
            let lines = (result.created.filter { $0.sessionFor == nil } + result.changes.map(\.after)).map { item in
                guard let start = item.startAt else { return item.title }
                return item.timePrecision == .exact
                    ? "\(item.title) at \(start.formatted(date: .abbreviated, time: .shortened))"
                    : "\(item.title) on \(start.formatted(date: .abbreviated, time: .omitted))"
            }
            parts.append("(Proposed, not added yet: " + lines.joined(separator: ", ") + ". They can tap Add these.)")
            return parts.joined(separator: " ")
        }
        if let answer = result.answer { parts.append(answer) }
        if let summary = result.summary {
            parts.append(summary)
        } else if !result.isEmpty {
            let titles = result.created.filter { $0.sessionFor == nil }.map(\.title) + result.changes.map(\.after.title)
            if !titles.isEmpty { parts.append("Saved: " + titles.joined(separator: ", ")) }
        }
        if result.summary == nil {
            for change in result.listChanges {
                let verb: String
                switch change.kind {
                case .added: verb = "Added"
                case .checked: verb = "Checked off"
                case .removed: verb = "Removed"
                case .loved: verb = "Loved"
                case .updated: verb = "Updated"
                }
                parts.append("\(verb) \(change.after.text) on \(change.list.name).")
            }
        }
        let picked = (result.created + result.changes.map(\.after)).filter { result.pickedTimes.contains($0.id) }
        if !picked.isEmpty {
            let times = picked.map { item in
                "\(item.title) at \(item.startAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "?")"
            }
            parts.append("(The app picked free times: " + times.joined(separator: ", ") + ".)")
        }
        for group in Deadlines.booked(in: result.created) {
            parts.append("(The app " + Deadlines.bookedLine(group.sessions, deadline: group.deadline, now: Date(), calendar: .current)
                .replacingOccurrences(of: "Booked", with: "booked").replacingOccurrences(of: " Tap one to move it.", with: "") + ")")
        }
        if !result.remembered.isEmpty {
            parts.append("(Remembered: " + result.remembered.map(\.text).joined(separator: "; ") + ".)")
        }
        if !result.habitEdits.isEmpty {
            parts.append("(Habits: " + result.habitEdits.map(CaptureMapper.habitEditLine).joined(separator: "; ") + ".)")
        }
        if !result.habitChanges.isEmpty {
            let lines = result.habitChanges.map { change in
                "\(change.habit.name) \(change.checked ? "done" : "taken off") \(change.day)"
            }
            parts.append("(Habits logged: " + lines.joined(separator: "; ") + ".)")
        }
        if let free = result.freeTimes, !free.with.isEmpty {
            // Friends' times stay on the phone: only that the app showed them.
            parts.append("(The app checked " + free.with.joined(separator: ", ")
                         + " on the phone, using only what each shares. Their times aren't shown to you.)")
        } else if let free = result.freeTimes {
            let times = free.options.map { $0.formatted(date: .abbreviated, time: .shortened) }
            parts.append("(The app offered free times" + (free.title.isEmpty ? "" : " for \(free.title)") + ": "
                         + (times.isEmpty ? "none found" : times.joined(separator: ", ")) + ". Tapping one adds it.)")
        }
        if !result.scheduleChanges.isEmpty {
            parts.append("(Work/school hours: " + result.scheduleChanges.map(CaptureMapper.scheduleLine).joined(separator: "; ") + ".)")
        }
        if !result.forgotten.isEmpty {
            parts.append("(Forgot: " + result.forgotten.map(\.text).joined(separator: "; ") + ".)")
        }
        if !result.suggestions.isEmpty {
            parts.append("(Suggested from their lists: " + result.suggestions.map(\.entry.text).joined(separator: ", ") + ".)")
        }
        if let question = result.question { parts.append(question) }
        if undone { parts.append("(They tapped Undo, so none of that was kept.)") }
        return parts.isEmpty ? "(Nothing to add or change.)" : parts.joined(separator: " ")
    }
}
