import Foundation

/// A wake-up for one important morning plan: a real alarm with its own sound, then a
/// short chat that keeps checking I'm actually up. Stopping the alarm doesn't count;
/// only answering does. Miss a check-in and the alarm comes back.
///
/// Pure data and rules here; WakeUpCenter does the alarms and notifications.
struct WakeUp: Codable, Equatable, Identifiable {
    var id: String { itemId }
    /// The plan it's for ("practice" for a practice run).
    var itemId: String
    var title: String
    /// When the plan starts.
    var eventAt: Date
    /// When the alarm goes off.
    var wakeAt: Date
    /// How long the chat keeps me company once I first answer.
    var minutes: Int = WakeUp.defaultMinutes

    /// When I first answered (the chat's clock starts here).
    var startedAt: Date?
    /// Real answers so far (not "5 more min"). Sets how hard the next question is.
    var step: Int = 0
    /// When the next check-in is due.
    var nextPromptAt: Date?
    var messages: [Message] = []
    var finishedAt: Date?
    /// Steps since the alarm at my last answer, to see if I've moved since.
    var stepsAt: Int?

    struct Message: Codable, Equatable, Identifiable {
        var id = UUID().uuidString
        var fromMe: Bool
        var text: String
        /// When it shows up. wait.'s next question is written ahead, for its time.
        var at: Date
    }

    static let defaultMinutes = 20
    static let practiceId = "practice"
}

/// How hard a check-in is to answer: easy while I'm still half asleep, real
/// sentences once I should be awake.
enum WakeLevel: Equatable {
    /// One tap: "I'm up 👀" or "5 more min 😩".
    case tap
    /// A word or two.
    case word
    /// A real answer, a few words, different from the ones before.
    case sentence
}

enum WakeUps {
    static let imUp = "I'm up 👀"
    static let fiveMore = "5 more min 😩"

    /// Answers needed before it can say bye (2 taps, 2 words, then at least 1 sentence).
    static let requiredSteps = 5
    /// No answer this long after a check-in and the alarm goes off again.
    static let grace: TimeInterval = 2 * 60
    /// How often a missed wake-up rings again.
    static let ringEvery: TimeInterval = 3 * 60
    /// Alarms set ahead at once: enough to keep ringing for half an hour.
    static let ringCount = 10
    /// The first few check-ins come every 3 minutes, then every 5.
    static let fastChecks = 3
    /// Walking around this many steps since the alarm: I'm clearly up, check less often.
    static let walkingSteps = 200

    // MARK: - Which plans

    /// An important plan in the morning: a must or can't-miss plan with a time,
    /// starting between 4 AM and noon.
    static func isCandidate(_ item: Item, calendar: Calendar) -> Bool {
        guard item.status == .open, item.kind == .plan, item.timePrecision == .exact,
              let start = item.startAt,
              item.importance == .must || item.firmness == .locked else { return false }
        let hour = calendar.component(.hour, from: start)
        return hour >= 4 && hour < 12
    }

    /// The night-before ask, at 9 PM the evening before. Nil when that's passed.
    static func offerAt(for item: Item, now: Date, calendar: Calendar) -> Date? {
        guard let start = item.startAt,
              let eve = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: start)),
              let at = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: eve),
              at > now else { return nil }
        return at
    }

    /// An hour before, on a 5-minute mark: 8:30 → 7:30, 8:10 → 7:10.
    static func defaultWakeAt(for eventAt: Date, calendar: Calendar) -> Date {
        let hourBefore = eventAt.addingTimeInterval(-3600)
        let minute = calendar.component(.minute, from: hourBefore)
        let rounded = calendar.date(bySetting: .second, value: 0, of: hourBefore) ?? hourBefore
        return rounded.addingTimeInterval(-Double(minute % 5) * 60)
    }

    static func make(for item: Item, wakeAt: Date? = nil, minutes: Int = WakeUp.defaultMinutes,
                     calendar: Calendar) -> WakeUp? {
        guard let start = item.startAt else { return nil }
        return WakeUp(itemId: item.id, title: item.title, eventAt: start,
                      wakeAt: wakeAt ?? defaultWakeAt(for: start, calendar: calendar), minutes: minutes)
    }

    // MARK: - The chat

    static func level(step: Int) -> WakeLevel {
        switch step {
        case 0..<2: return .tap
        case 2..<4: return .word
        default: return .sentence
        }
    }

    /// The level of whatever question is up now.
    static func level(of wake: WakeUp) -> WakeLevel { level(step: wake.step) }

    /// What wait. asks at each step.
    static func question(step: Int, wake: WakeUp, calendar: Calendar) -> String {
        let time = wake.eventAt.formatted(date: .omitted, time: .shortened)
        let sentences = [
            "What are you wearing today?",
            "What's for breakfast?",
            "Tell me one thing you're doing after \(wake.title).",
            "What's the first thing you'll do when you get there?",
            "What else is happening today?",
            "Tell me something you're looking forward to this week.",
        ]
        switch step {
        case 0: return "Good morning ☀️ \(wake.title) at \(time). You up?"
        case 1: return "Eyes open? Sit up for me."
        case 2: return "How'd you sleep?"
        case 3: return "Coffee, tea or water first?"
        default: return sentences[(step - 4) % sentences.count]
        }
    }

    enum Check: Equatable {
        case ok
        case tryAgain(String)
    }

    /// Whether an answer counts. Sleepy-proof, not a test: just real words, and
    /// not the same thing over and over.
    static func check(_ text: String, level: WakeLevel, earlier: [String]) -> Check {
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return .tryAgain("Say something 🙂") }
        switch level {
        case .tap:
            return .ok
        case .word:
            let letters = answer.filter(\.isLetter).count
            if letters < 2 { return .tryAgain("Use your words 🙂 A word or two.") }
        case .sentence:
            let words = answer.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0.count >= 2 }
            if words.count < 2 || answer.filter(\.isLetter).count < 8 {
                return .tryAgain("A real answer this time, a few words 🙂")
            }
        }
        let key = normalized(answer)
        if level != .tap, earlier.contains(where: { normalized($0) == key }) {
            return .tryAgain("You said that already 😏 Something new.")
        }
        return .ok
    }

    /// Minutes until the next check-in: 3 at first, then 5; a bit longer while I'm walking around.
    static func interval(afterStep step: Int, steps: Int?) -> TimeInterval {
        let base: TimeInterval = step < fastChecks ? 3 * 60 : 5 * 60
        let walking = (steps ?? 0) >= walkingSteps
        return base + (walking ? 2 * 60 : 0)
    }

    enum Outcome: Equatable {
        /// Counted; the next check-in is at this time.
        case next(Date)
        /// Didn't count; the same question is still up.
        case tryAgain(String)
        /// Up for long enough. Bye.
        case finished
    }

    /// Takes an answer: records it, and either sets up the next question or says bye.
    static func reply(_ text: String, to wake: inout WakeUp, steps: Int? = nil, now: Date,
                      calendar: Calendar) -> Outcome {
        guard wake.finishedAt == nil else { return .finished }
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let earlier = wake.messages.filter(\.fromMe).map(\.text)
        // Drop the question written ahead for later: it's being answered now instead.
        wake.messages.removeAll { !$0.fromMe && $0.at > now }
        wake.messages.append(.init(fromMe: true, text: answer, at: now))

        let level = level(of: wake)
        if case .tryAgain(let why) = check(answer, level: level, earlier: earlier) {
            wake.messages.append(.init(fromMe: false, text: why, at: now))
            return .tryAgain(why)
        }

        if wake.startedAt == nil { wake.startedAt = now }
        let snoozed = level == .tap && answer == fiveMore
        if !snoozed { wake.step += 1 }

        let endsAt = (wake.startedAt ?? now).addingTimeInterval(Double(wake.minutes) * 60)
        if now >= endsAt && wake.step >= requiredSteps {
            wake.finishedAt = now
            wake.nextPromptAt = nil
            wake.messages.append(.init(fromMe: false, text: "You're up. Go get 'em ✨", at: now))
            return .finished
        }

        let next = now.addingTimeInterval(snoozed ? 3 * 60 : interval(afterStep: wake.step, steps: steps))
        wake.nextPromptAt = next
        let ask = snoozed ? "Okay, 3 minutes 😌 Still with me?" : question(step: wake.step, wake: wake, calendar: calendar)
        let note = stepNote(total: steps, before: wake.stepsAt, step: wake.step)
        if let steps { wake.stepsAt = steps }
        wake.messages.append(.init(fromMe: false, text: [note, ask].compactMap { $0 }.joined(separator: " "), at: next))
        return .next(next)
    }

    /// The first question, written for the moment the alarm goes off.
    static func opening(_ wake: inout WakeUp, calendar: Calendar) {
        guard wake.messages.isEmpty else { return }
        wake.messages.append(.init(fromMe: false, text: question(step: 0, wake: wake, calendar: calendar),
                                   at: wake.wakeAt))
    }

    /// A word about my steps, in front of the next question: cheering when I'm moving,
    /// a push when I'm clearly still in bed. Nil without step counting, or too early to say.
    static func stepNote(total: Int?, before: Int?, step: Int) -> String? {
        guard let total else { return nil }
        let moved = total - (before ?? 0)
        if moved >= 100 { return "You're moving, nice 👟 \(total) steps so far." }
        if step >= 2 && total < 20 {
            return total == 0 ? "You haven't taken a single step. Get up! 😤" : "Only \(total) steps so far. Get up! 😤"
        }
        if step >= 3 && moved < 20 { return "You stopped moving 👀 Up you get." }
        return nil
    }

    // MARK: - When the alarm rings

    /// Every time the alarm should ring from now on, if I stop answering. Before I've
    /// answered at all: from the wake-up time, every 3 minutes. Mid-chat: 2 minutes
    /// after the next check-in, then every 3. Nothing once it's done.
    static func alarmTimes(for wake: WakeUp, now: Date) -> [Date] {
        guard wake.finishedAt == nil else { return [] }
        let first: Date
        if wake.startedAt == nil {
            first = wake.wakeAt
        } else if let next = wake.nextPromptAt {
            first = next.addingTimeInterval(grace)
        } else {
            return []
        }
        // A wake-up nobody answered stops when the plan starts.
        let stop = wake.startedAt == nil ? max(wake.eventAt, wake.wakeAt.addingTimeInterval(1)) : .distantFuture
        return (0..<ringCount)
            .map { first.addingTimeInterval(Double($0) * ringEvery) }
            .filter { $0 > now && $0 < stop }
    }

    /// The wake-up whose chat is on now: rung, not finished, plan not long gone.
    static func active(_ wakes: [WakeUp], now: Date) -> WakeUp? {
        wakes
            .filter { $0.finishedAt == nil && $0.wakeAt <= now && $0.eventAt.addingTimeInterval(3600) > now }
            .min { $0.wakeAt < $1.wakeAt }
    }

    /// Wake-ups follow their plans: a moved plan moves its alarm by as much; a
    /// finished, dropped or deleted one loses it (unless the chat is already going).
    /// Old ones are cleared.
    static func follow(_ wakes: [WakeUp], items: [Item], now: Date) -> [WakeUp] {
        wakes.compactMap { wake in
            var wake = wake
            if wake.eventAt.addingTimeInterval(6 * 3600) < now { return nil }
            guard wake.itemId != WakeUp.practiceId else { return wake }
            let inSession = wake.startedAt != nil && wake.finishedAt == nil
            guard let item = items.first(where: { $0.id == wake.itemId }),
                  item.status == .open || item.status == .waiting,
                  item.timePrecision == .exact, let start = item.startAt else {
                return inSession ? wake : nil
            }
            wake.title = item.title
            if start != wake.eventAt && wake.startedAt == nil {
                wake.wakeAt = wake.wakeAt.addingTimeInterval(start.timeIntervalSince(wake.eventAt))
                wake.eventAt = start
                wake.messages = []
                if wake.wakeAt <= now { return nil }
            }
            return wake
        }
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
