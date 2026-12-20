import Foundation

/// A wake-up for one important morning plan: a real alarm with its own sound. By
/// default that's all (41.1): I'm up, or stopping it, and it's done. With Stay with me
/// on, a short chat keeps checking I'm actually up: stopping the alarm doesn't count,
/// only answering does, and a missed check-in brings the alarm back. End stops it.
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
    /// How long the chat keeps me company once I first answer. 0 = Stay with me off:
    /// just the alarm.
    var minutes: Int = WakeUp.defaultMinutes
    /// How pushy. Optional so wake-ups saved before this was a choice still load.
    var strictness: WakeStrictness?
    /// Buttons first, or typing from the start.
    var answers: WakeAnswerStyle?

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
    /// What I last said I'm doing ("doing my makeup"), so it reacts to it.
    var status: WakeStatus?
    /// The one 10-minute shower pass is used.
    var usedShowerPass: Bool?
    /// I stopped the alarm (Stop or the power button) without answering: it's back at this time.
    var ringAgainAt: Date?

    var pushiness: WakeStrictness { strictness ?? .regular }
    var answerStyle: WakeAnswerStyle { answers ?? .buttonsFirst }
    /// Stay with me is off: just the alarm, no check-ins.
    var isQuick: Bool { minutes == 0 }
    /// Answers needed before it says bye: fewer for a short stay (a check-in comes
    /// every few minutes, so 5 minutes only fits about 2).
    var requiredSteps: Int {
        isQuick ? 1 : max(2, min(pushiness.requiredSteps, minutes / 3 + 1))
    }

    struct Message: Codable, Equatable, Identifiable {
        var id = UUID().uuidString
        var fromMe: Bool
        var text: String
        /// When it shows up. wait.'s next question is written ahead, for its time.
        var at: Date
    }

    /// Stay with me is off to start (41.1).
    static let defaultMinutes = 0
    /// How long Stay with me lasts (41.3). 5 when it's first turned on.
    static let stayChoices = [5, 10, 15]
    static let firstStay = 5
    /// Off, or one of the stay lengths. Older saved lengths (20, 30) read as 15.
    static func clamped(_ minutes: Int) -> Int {
        minutes <= 0 ? 0 : stayChoices.first { $0 >= minutes } ?? stayChoices.last!
    }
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

    static let stillGoing = "👍 Still going"

    /// Alarms set ahead at once: enough to keep ringing for half an hour.
    static let ringCount = 10
    /// Before the first answer, the first few rings come a minute apart.
    static let quickRings = 5
    /// "5 more min" on the alarm (41.4).
    static let snoozeAlarm: TimeInterval = 5 * 60
    /// Night-before offers for morning plans (You › Wake-ups, 41.7). On unless turned off.
    static let offersKey = "wakeUpOffers"
    static func offers(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: offersKey) as? Bool ?? true
    }
    /// What wait. says when I end it or I'm up from the alarm.
    static let upBye = "You're up. Go get 'em ✨"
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
                     strictness: WakeStrictness = .regular, answers: WakeAnswerStyle = .buttonsFirst,
                     calendar: Calendar) -> WakeUp? {
        guard let start = item.startAt else { return nil }
        return WakeUp(itemId: item.id, title: item.title, eventAt: start,
                      wakeAt: wakeAt ?? defaultWakeAt(for: start, calendar: calendar), minutes: minutes,
                      strictness: strictness, answers: answers)
    }

    // MARK: - The chat

    static func level(step: Int, answers: WakeAnswerStyle = .buttonsFirst) -> WakeLevel {
        switch (answers, step) {
        case (.buttonsFirst, 0..<2): return .tap
        case (.buttonsFirst, 2..<4), (.typingOnly, 0..<2): return .word
        default: return .sentence
        }
    }

    /// The level of whatever question is up now. Rushing: just taps.
    static func level(of wake: WakeUp) -> WakeLevel {
        wake.status == .rushing ? .tap : level(step: wake.step, answers: wake.answerStyle)
    }

    /// What wait. asks at each step.
    static func question(step: Int, wake: WakeUp, calendar: Calendar) -> String {
        let time = wake.eventAt.formatted(date: .omitted, time: .shortened)
        if step > 0 {
            switch wake.status {
            case .rushing:
                return "Still going? 👍"
            case .gettingReady:
                let ready = ["What look are we going for today?", "Hair up or down?",
                             "What's playing while you get ready?", "Almost done? What's left?"]
                return ready[step % ready.count]
            case .teeth, .shower:
                return ["What's next after that?", "What are you wearing today?"][step % 2]
            default:
                break
            }
        }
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

    /// Time until the next check-in. Regular: 3 minutes at first, then 5. In my ear:
    /// every 2. Light: every 7. A bit longer while I'm walking around.
    static func interval(afterStep step: Int, steps: Int?, strictness: WakeStrictness = .regular) -> TimeInterval {
        let walking = (steps ?? 0) >= walkingSteps
        switch strictness {
        case .strict: return (walking ? 3 : 2) * 60
        case .regular: return (step < fastChecks ? 3 : 5) * 60 + (walking ? 2 * 60 : 0)
        case .light: return (walking ? 9 : 7) * 60
        }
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
        wake.ringAgainAt = nil
        // Drop the question written ahead for later: it's being answered now instead.
        wake.messages.removeAll { !$0.fromMe && $0.at > now }
        wake.messages.append(.init(fromMe: true, text: answer, at: now))

        let level = level(of: wake)
        // "Doing my makeup", "en la ducha": counts as an answer, whatever the level.
        let status = WakeStatus.find(in: answer)
        if status == nil, case .tryAgain(let why) = check(answer, level: level, earlier: earlier) {
            wake.messages.append(.init(fromMe: false, text: why, at: now))
            return .tryAgain(why)
        }

        if wake.startedAt == nil { wake.startedAt = now }
        let snoozed = level == .tap && answer == fiveMore && status == nil
        if !snoozed { wake.step += 1 }

        var showerPass = false
        if let status {
            let firstShower = status == .shower && wake.usedShowerPass != true
            wake.status = status
            if status == .shower { showerPass = firstShower; wake.usedShowerPass = true }
            wake.messages.append(.init(fromMe: false, text: status.acknowledgment(firstShower: firstShower), at: now))
            // Out the door or at my desk: up for sure.
            if status.ends {
                wake.finishedAt = now
                wake.nextPromptAt = nil
                return .finished
            }
        }

        let endsAt = (wake.startedAt ?? now).addingTimeInterval(Double(wake.minutes) * 60)
        if now >= endsAt && wake.step >= wake.requiredSteps {
            wake.finishedAt = now
            wake.nextPromptAt = nil
            wake.messages.append(.init(fromMe: false, text: upBye, at: now))
            return .finished
        }

        let wait = showerPass ? WakeStatus.showerPass
            : snoozed ? wake.pushiness.snooze
            : interval(afterStep: wake.step, steps: steps, strictness: wake.pushiness)
        let next = now.addingTimeInterval(wait)
        wake.nextPromptAt = next
        let ask = snoozed ? "Okay, \(Int(wait / 60)) minutes 😌 Still with me?" : question(step: wake.step, wake: wake, calendar: calendar)
        let note = stepNote(total: steps, before: wake.stepsAt, step: wake.step,
                            quiet: wake.status?.stillOnPurpose ?? false)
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
    static func stepNote(total: Int?, before: Int?, step: Int, quiet: Bool = false) -> String? {
        guard let total else { return nil }
        let moved = total - (before ?? 0)
        if moved >= 100 { return "You're moving, nice 👟 \(total) steps so far." }
        // Sitting at the vanity or in the shower on purpose: no nagging.
        if quiet { return nil }
        if step >= 2 && total < 20 {
            return total == 0 ? "You haven't taken a single step. Get up! 😤" : "Only \(total) steps so far. Get up! 😤"
        }
        if step >= 3 && moved < 20 { return "You stopped moving 👀 Up you get." }
        return nil
    }

    // MARK: - When the alarm rings

    /// Every time the alarm should ring from now on, if I stop answering. Before I've
    /// answered at all: from the wake-up time (or from the end of "5 more min"), every
    /// minute for the first 5, then every few minutes. Mid-chat: a bit after the next
    /// check-in, then every few minutes. Nothing once it's done.
    static func alarmTimes(for wake: WakeUp, now: Date) -> [Date] {
        guard wake.finishedAt == nil else { return [] }
        let every = wake.pushiness.ringEvery
        var times: [Date]
        if wake.startedAt == nil {
            let from = max(wake.wakeAt, wake.ringAgainAt ?? wake.wakeAt)
            let quick = (0..<quickRings).map { from.addingTimeInterval(Double($0) * 60) }
            let lastQuick = quick.last ?? wake.wakeAt
            times = quick + (1...(ringCount - quickRings)).map { lastQuick.addingTimeInterval(Double($0) * every) }
        } else if let next = wake.nextPromptAt {
            let first = next.addingTimeInterval(wake.pushiness.grace)
            times = (0..<ringCount).map { first.addingTimeInterval(Double($0) * every) }
        } else {
            return []
        }
        // "5 more min": nothing rings before it's over.
        if let again = wake.ringAgainAt { times = times.filter { $0 > again } + [again] }
        // A wake-up nobody answered stops when the plan starts.
        let stop = wake.startedAt == nil ? max(wake.eventAt, wake.wakeAt.addingTimeInterval(1)) : .distantFuture
        return Array(Set(times.filter { $0 > now && $0 < stop })).sorted()
    }

    /// The alarm's Stop button. Just the alarm (Stay with me off): that's "I'm up", done.
    /// With Stay with me on it reads "5 more min": stopping doesn't count, only answering.
    /// False when there's nothing to change.
    static func stopped(_ wake: inout WakeUp, now: Date) -> Bool {
        guard wake.finishedAt == nil, wake.wakeAt <= now.addingTimeInterval(60) else { return false }
        if wake.isQuick {
            end(&wake, now: now)
        } else {
            wake.ringAgainAt = now.addingTimeInterval(snoozeAlarm)
        }
        return true
    }

    /// "5 more min" on a quick alarm: quiet for 5 minutes, then it rings again.
    static func snoozed(_ wake: inout WakeUp, now: Date) -> Bool {
        guard wake.finishedAt == nil, wake.wakeAt <= now.addingTimeInterval(60) else { return false }
        wake.ringAgainAt = now.addingTimeInterval(snoozeAlarm)
        return true
    }

    /// End (41.6), or I'm up on a quick alarm: no more questions, no more alarms.
    static func end(_ wake: inout WakeUp, now: Date) {
        guard wake.finishedAt == nil else { return }
        wake.finishedAt = now
        wake.nextPromptAt = nil
        wake.ringAgainAt = nil
        if wake.startedAt == nil { wake.startedAt = now }
        // The next question, written ahead, won't be asked.
        wake.messages.removeAll { !$0.fromMe && $0.at > now }
        wake.messages.append(.init(fromMe: false, text: upBye, at: now))
    }

    /// How far into Stay with me (41.5): minutes since the first answer, of how many.
    /// Nil for a quick alarm or before the first answer.
    static func progress(_ wake: WakeUp, now: Date) -> (done: Int, of: Int)? {
        guard !wake.isQuick, let started = wake.startedAt else { return nil }
        let done = Int(now.timeIntervalSince(started) / 60)
        return (min(max(done, 0), wake.minutes), wake.minutes)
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
            // A practice run, or a shift (not an item: its time comes from the schedule).
            guard wake.itemId != WakeUp.practiceId, !wake.itemId.hasPrefix(WorkDay.shiftPrefix) else { return wake }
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
