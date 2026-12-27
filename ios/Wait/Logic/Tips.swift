import Foundation

/// Things wait. can do that people miss. Each one gets a ✓ in Settings → Help once
/// I've used it, and a tip on Home can point me to one I haven't.
enum Feature: String, CaseIterable, Codable, Identifiable {
    case startHabit, challenge, monthEmoji
    case seeWith, whatNow, occasion, circles
    case holdToTalk, snap, friend, notificationStyle, bigCards, keepReminding, myPlaces, wakeUps, freeTime

    var id: String { rawValue }

    /// Added lately: "NEW" in Things wait. can do.
    var isNew: Bool {
        switch self {
        case .startHabit, .challenge, .monthEmoji: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .startHabit: return "Start a habit"
        case .challenge: return "Challenge a friend"
        case .monthEmoji: return "Pick a day's emoji"
        case .seeWith: return "See your time with friends"
        case .whatNow: return "What should I do?"
        case .occasion: return "Make an occasion"
        case .circles: return "Circles"
        case .holdToTalk: return "Hold to talk"
        case .snap: return "Snap a flyer or screenshot"
        case .friend: return "Add a friend"
        case .notificationStyle: return "Notification style"
        case .bigCards: return "Big cards"
        case .keepReminding: return "Keep reminding me"
        case .myPlaces: return "My places"
        case .wakeUps: return "Wake-ups"
        case .freeTime: return "Ask “when am I free?”"
        }
    }

    var detail: String {
        switch self {
        case .startHabit: return "Counted by the week, no streaks to lose"
        case .challenge: return "Keep a habit together, loser buys coffee"
        case .monthEmoji: return "Calendar › Month, hold a day"
        case .seeWith: return "Calendar › See with…"
        case .whatNow: return "One idea at a time, when you ask"
        case .occasion: return "Let friends vote on the day"
        case .circles: return "Invite your crew in one tap"
        case .holdToTalk: return "Hold the wait. button and just talk"
        case .snap: return "It turns into plans"
        case .friend: return "Share a plan or a list with them"
        case .notificationStyle: return "Demure, Dynamic or Loud"
        case .bigCards: return "Your next can't-miss thing on the lock screen"
        case .keepReminding: return "Till you do it, like vitamins"
        case .myPlaces: return "Gym check-ins happen on their own"
        case .wakeUps: return "For early plans you can't sleep through"
        case .freeTime: return "It finds times around your plans"
        }
    }

    /// What "Try it" opens.
    var tryIt: TipAction {
        switch self {
        case .startHabit: return .habits
        case .challenge: return .newChallenge
        case .monthEmoji: return .month
        case .seeWith: return .seeWith
        case .whatNow: return .whatNow
        case .occasion: return .occasion
        case .circles: return .friends
        case .holdToTalk: return .chat(.voice)
        case .snap: return .photos
        case .friend: return .friends
        case .notificationStyle, .bigCards: return .notificationStyle
        case .keepReminding: return .chat(.text("Remind me to take my vitamins every morning, and keep reminding me till I do"))
        case .myPlaces: return .myPlaces
        case .wakeUps: return .chat(.text("Wake me up an hour before my first thing tomorrow"))
        case .freeTime: return .chat(.text("When am I free this week?"))
        }
    }
}

/// Where a tip's button takes me.
enum TipAction: Equatable {
    enum Chat: Equatable {
        case voice
        /// The words go in the box; nothing sends until I tap send.
        case text(String)
    }

    case chat(Chat)
    case photos
    case friends
    case notificationStyle
    case myPlaces
    /// The Calendar, with See with… open.
    case seeWith
    /// What should I do?
    case whatNow
    /// The Add form, set to 🎊 Occasion.
    case occasion
    /// The Habits tab.
    case habits
    /// The Habits tab, with Challenge a friend open.
    case newChallenge
    /// The Calendar, on Month.
    case month
    /// Sets the usual wake-up for this plan, then shows it to adjust.
    case wakeUp(itemId: String)
    /// Just "Got it".
    case none
}

/// One tip on Home.
struct HomeTip: Equatable, Identifiable {
    let feature: Feature
    let title: String
    let body: String
    let yes: String
    let action: TipAction

    var id: String { feature.rawValue }
}

/// What I've used and which tips I've answered. On this phone only; never synced.
struct TipLog: Codable, Equatable {
    static let key = "tipLog"

    var used: Set<Feature> = []
    /// Tips I said Show me, Not now or ✕ to: they never come back.
    var answered: Set<Feature> = []
    /// The first day wait. was opened: no tips that day.
    var firstSeen: Date?
    /// The day a tip last showed ("2026-12-11") and which one: one tip a day at most.
    var shownDay: String?
    var shownTip: Feature?

    static func load(_ defaults: UserDefaults = .standard) -> TipLog {
        guard let data = defaults.data(forKey: key),
              let log = try? JSONDecoder().decode(TipLog.self, from: data) else { return TipLog() }
        return log
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    /// I used it: its tip never shows and it gets a ✓.
    static func markUsed(_ feature: Feature, _ defaults: UserDefaults = .standard) {
        var log = load(defaults)
        guard log.used.insert(feature).inserted else { return }
        log.save(defaults)
    }
}

/// What a tip can look at. Built from the store on Home; plain values so it's testable.
struct TipContext {
    var items: [Item]
    /// Signed in with test mode off, so friends work.
    var friendsAvailable: Bool
    /// My must-dos already get big cards.
    var mustIsBig: Bool
    /// Plans I already have a wake-up for.
    var wakeItemIds: Set<String> = []
    /// A friend who shares their free time with me, if any.
    var sharingFriend: String? = nil
    /// How many friends I have, and how many circles.
    var friendCount = 0
    var circleCount = 0
    var habitCount = 0
    /// The server has challenges on for me (only the owner and invited friends, for now).
    var challengesShown = false
}

enum Tips {
    /// Features I've clearly used, from what's already on my phone. Catches up people
    /// who used them before tips existed.
    static func alreadyUsed(items: [Item], friends: Int, places: Int, wakes: Int, pickedStyle: Bool,
                            circles: Int = 0, habits: Int = 0, challenges: Int = 0) -> Set<Feature> {
        var used: Set<Feature> = []
        if habits > 0 { used.insert(.startHabit) }
        if challenges > 0 { used.insert(.challenge) }
        if circles > 0 { used.insert(.circles) }
        if items.contains(where: { $0.keepReminding != nil && $0.deletedAt == nil }) { used.insert(.keepReminding) }
        if friends > 0 { used.insert(.friend) }
        if places > 0 { used.insert(.myPlaces) }
        if wakes > 0 { used.insert(.wakeUps) }
        if pickedStyle { used.insert(.notificationStyle) }
        return used
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Today's tip, or nil. Never on the first day; one a day at most; a tip I answered
    /// or a feature I've used never comes back. Tips about something on my calendar come first.
    static func pick(_ context: TipContext, log: TipLog, now: Date, calendar: Calendar) -> HomeTip? {
        guard let first = log.firstSeen, !calendar.isDate(first, inSameDayAs: now), first < now else { return nil }
        let today = dayKey(now, calendar: calendar)
        let open: (Feature) -> Bool = { !log.used.contains($0) && !log.answered.contains($0) }

        if log.shownDay == today {
            // Already had today's tip: keep showing it until I answer it, then none till tomorrow.
            guard let shown = log.shownTip, open(shown) else { return nil }
            return candidates(context, now: now, calendar: calendar).first { $0.feature == shown }
        }
        return candidates(context, now: now, calendar: calendar).first { open($0.feature) }
    }

    /// Every tip that fits right now, best first.
    static func candidates(_ context: TipContext, now: Date, calendar: Calendar) -> [HomeTip] {
        let open = context.items.filter { $0.status == .open && $0.deletedAt == nil }
        let soon = open
            .filter { item in
                guard item.timePrecision == .exact, let start = item.startAt else { return false }
                return start > now && start < now.addingTimeInterval(36 * 3600)
            }
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
        var tips: [HomeTip] = []

        // Right after something happens that makes a newer feature useful.
        if context.friendsAvailable, let name = context.sharingFriend {
            tips.append(HomeTip(
                feature: .seeWith,
                title: "See your week with \(name) 👀",
                body: "\(name) shares when they're free. Find a time without texting back and forth.",
                yes: "Try it", action: .seeWith))
        }
        if context.friendsAvailable,
           let group = open.first(where: { $0.kind == .plan && ($0.people?.count ?? 0) >= 3 && ($0.startAt ?? now) > now }) {
            tips.append(HomeTip(
                feature: .occasion,
                title: "Lots of people for \(group.title)? 🎊",
                body: "Make an occasion and let everyone vote on the day.",
                yes: "Try it", action: .occasion))
        }
        if context.friendsAvailable, context.friendCount >= 3, context.circleCount == 0 {
            tips.append(HomeTip(
                feature: .circles,
                title: "Make a circle 🔒",
                body: "Put your crew in a circle and invite them all in one tap. Only you see it.",
                yes: "Try it", action: .friends))
        }

        if let early = soon.first(where: {
            WakeUps.isCandidate($0, calendar: calendar) && !context.wakeItemIds.contains($0.id)
        }), let start = early.startAt {
            tips.append(HomeTip(
                feature: .wakeUps,
                title: "Early start ⏰",
                body: "\(early.title) is at \(time(start, calendar: calendar)). Want wait. to make sure you're up?",
                yes: "Wake me up", action: .wakeUp(itemId: early.id)))
        }

        if !context.mustIsBig, let must = soon.first(where: { NotificationGroup.of($0) == .must }),
           let start = must.startAt {
            tips.append(HomeTip(
                feature: .bigCards,
                title: "See \(must.title) on your lock screen 📱",
                body: "It's at \(time(start, calendar: calendar)) and you can't miss it. Want a big card an hour before, with a buzz?",
                yes: "Show me", action: .notificationStyle))
        }

        if let repeating = open.first(where: { $0.repeatRule != nil && $0.kind != .plan && $0.keepReminding == nil }) {
            tips.append(HomeTip(
                feature: .keepReminding,
                title: "Keep reminding you? 🔁",
                body: "wait. can keep pinging you about \(repeating.title) till you check it off.",
                yes: "Show me",
                action: .chat(.text("Keep reminding me about \(repeating.title) till I do it"))))
        }

        let weekAhead = now.addingTimeInterval(7 * 86400)
        let plansThisWeek = open.filter { item in
            guard item.kind == .plan, let start = item.startAt else { return false }
            return start > now && start < weekAhead
        }
        if plansThisWeek.count >= 3 {
            tips.append(HomeTip(
                feature: .freeTime,
                title: "Busy week? 🗓",
                body: "Ask “when am I free?” and wait. finds times around your plans.",
                yes: "Ask now", action: Feature.freeTime.tryIt))
        }

        if context.habitCount == 0 {
            tips.append(HomeTip(
                feature: .startHabit,
                title: "Something you want to do more? 🌱",
                body: "Make it a habit, like the gym 3 times a week. It's counted by the week, so there's no streak to lose.",
                yes: "Start one", action: .habits))
        } else if context.challengesShown, context.friendsAvailable, context.friendCount > 0 {
            tips.append(HomeTip(
                feature: .challenge,
                title: "Challenge a friend 🏆",
                body: "Keep a habit together for a few weeks. Loser buys coffee?",
                yes: "Try it", action: .newChallenge))
        }

        if open.contains(where: { $0.kind == .plan && ($0.startAt ?? .distantPast) > now }) {
            tips.append(HomeTip(
                feature: .monthEmoji,
                title: "Your month in emojis 🍝",
                body: "Calendar › Month shows each day's main thing as an emoji. Hold a day to pick another.",
                yes: "Show me", action: .month))
        }

        tips.append(HomeTip(
            feature: .snap,
            title: "Got a flyer or a screenshot? 📸",
            body: "Send a photo and wait. turns it into plans.",
            yes: "Send one", action: .photos))

        tips.append(HomeTip(
            feature: .holdToTalk,
            title: "Too tired to type? 🎙",
            body: "Hold the wait. button and just talk. Let go and it's added.",
            yes: "Got it", action: .none))

        if context.friendsAvailable {
            tips.append(HomeTip(
                feature: .friend,
                title: "Plans are better together 👯",
                body: "Add a friend to share a plan or a list with them.",
                yes: "Add one", action: .friends))
        }

        tips.append(HomeTip(
            feature: .notificationStyle,
            title: "How loud should wait. be? 🔔",
            body: "Pick Demure, Dynamic or Loud.",
            yes: "Pick one", action: .notificationStyle))

        return tips
    }

    private static func time(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}

/// A dashed button under a chat reply: something that fits what I just said.
/// Tapping it puts the words in the box; ignoring it, it goes away.
struct ChatTip: Equatable, Identifiable {
    let feature: Feature
    /// "⏰ Wake me up for Flight?"
    let label: String
    /// What goes in the box: "Wake me up for Flight".
    let text: String

    var id: String { feature.rawValue + text }
}

extension Tips {
    /// At most two, only for features I haven't used yet.
    static func chatTips(created: [Item], wakeUps: Set<String>, used: Set<Feature>, calendar: Calendar) -> [ChatTip] {
        var tips: [ChatTip] = []
        if !used.contains(.wakeUps),
           let early = created.first(where: { WakeUps.isCandidate($0, calendar: calendar) && !wakeUps.contains($0.id) }) {
            let text = "Wake me up for \(early.title)"
            tips.append(ChatTip(feature: .wakeUps, label: "⏰ \(text)?", text: text))
        }
        if !used.contains(.keepReminding),
           let daily = created.first(where: { $0.repeatRule != nil && $0.kind != .plan && $0.keepReminding == nil }) {
            let text = "Keep reminding me about \(daily.title) till I do it"
            tips.append(ChatTip(feature: .keepReminding, label: "🔁 \(text)?", text: text))
        }
        if !used.contains(.freeTime),
           let loose = created.first(where: { $0.kind == .task && $0.startAt == nil && $0.repeatRule == nil }) {
            let text = "When am I free for \(loose.title)?"
            tips.append(ChatTip(feature: .freeTime, label: "🗓 \(text)", text: text))
        }
        return Array(tips.prefix(2))
    }
}
