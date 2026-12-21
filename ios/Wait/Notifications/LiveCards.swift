import ActivityKit
import Foundation
import UserNotifications

/// Which big cards (Live Activities) should be on the lock screen right now. Pure, so
/// it's tested; `LiveCards` below starts and ends the real ones.
///
/// A card is for anything whose row in Notification style is "Big card":
/// - a plan or must-do with a time, from 1 hour before until 30 min after it starts,
///   unless I already answered it ("On my way");
/// - the evening check-in, for 3 hours from its time.
/// At most two item cards at once, soonest first, so the lock screen isn't a wall.
///
/// Snooze hides a card and brings it back 10 minutes later, same buttons. Once there
/// isn't 10 minutes left before it starts, the card turns "stale": Snooze goes away and
/// it stays put with On my way / Can't go / Tomorrow.
enum LiveCardPlan {
    struct Card: Equatable {
        /// One per item and start time (or per evening), so a card I swiped away
        /// doesn't come back.
        var key: String
        var attributes: WaitCardAttributes
        var state: WaitCardAttributes.ContentState
        /// After this it says "Now", then it's ended.
        var staleAt: Date
        var endAt: Date
    }

    static let after: TimeInterval = 30 * 60
    static let eveningFor: TimeInterval = 3 * 3600
    static let maxItemCards = 2

    static func cards(
        items: [Item],
        settings: NotificationSettings,
        rules: NotificationRules,
        now: Date,
        answered: [String: Date] = [:],
        snoozed: [String: Date] = [:],
        accent: Int = 0,
        calendar: Calendar = .current
    ) -> [Card] {
        var cards: [Card] = items
            .filter { item in
                guard item.status == .open || item.status == .waiting,
                      item.timePrecision == .exact, let start = item.startAt,
                      start > now.addingTimeInterval(-after),
                      showAt(item, start: start, rules: rules, calendar: calendar) <= now,
                      !KeepRemindingAnswers.isAnswered(item, in: answered) else { return false }
                return settings.level(for: NotificationGroup.of(item)) == .big
            }
            // Snoozed and not back yet: hidden.
            .filter { item in snoozed[item.id].map { $0 <= now } ?? true }
            .sorted { $0.startAt! < $1.startAt! }
            .prefix(maxItemCards)
            .map { itemCard($0, accent: accent, snoozedUntil: snoozed[$0.id]) }

        if settings.level(for: .sweep) == .big,
           let sweepAt = calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: now),
           now >= sweepAt, now < sweepAt.addingTimeInterval(eveningFor),
           let card = evening(items: items, at: now, planning: rules.planning, accent: accent, calendar: calendar) {
            var card = card
            card.staleAt = sweepAt.addingTimeInterval(eveningFor)
            card.endAt = card.staleAt
            cards.append(card)
        }
        return cards
    }

    /// How long Snooze hides a card. Also the last call: with less than this left
    /// before it starts, Snooze goes away.
    static let snoozeFor: TimeInterval = 10 * 60

    /// When a card shows: an hour before, not all day.
    static let showFor: TimeInterval = 60 * 60

    static func showAt(_ item: Item, start: Date, rules: NotificationRules, calendar: Calendar) -> Date {
        start.addingTimeInterval(-showFor)
    }

    static func itemCard(_ item: Item, accent: Int, snoozedUntil: Date? = nil) -> Card {
        let start = item.startAt ?? Date()
        // The time is on the right of the card, so this is where (or what kind of thing).
        let place = (item.place?.name ?? item.location).flatMap { $0.isEmpty ? nil : $0 }
        let subtitle = place ?? (item.kind == .plan ? "Plan" : "Must-do")
        // A snoozed card coming back is a new card, so "already shown" doesn't stop it.
        let base = "\(item.id).\(Int(start.timeIntervalSince1970))"
        return Card(
            key: snoozedUntil.map { "\(base).s\(Int($0.timeIntervalSince1970))" } ?? base,
            attributes: WaitCardAttributes(itemID: item.id, kind: item.kind == .plan ? .plan : .todo, accent: accent),
            state: .init(title: item.title, subtitle: subtitle, startsAt: start.timeIntervalSince1970, lines: []),
            // Stale = last call: the card drops Snooze by itself, even with the app closed.
            staleAt: start.addingTimeInterval(-snoozeFor),
            endAt: start.addingTimeInterval(after))
    }

    /// A card for the server to start later, while the app is closed.
    struct Scheduled: Equatable {
        var card: Card
        var fireAt: Date
    }

    static let aheadFor: TimeInterval = 24 * 3600
    static let maxScheduled = 12

    /// The next day's cards and when each shows: an hour before, and the evening
    /// check-in at its time.
    static func upcoming(
        items: [Item],
        settings: NotificationSettings,
        rules: NotificationRules,
        now: Date,
        answered: [String: Date] = [:],
        snoozed: [String: Date] = [:],
        accent: Int = 0,
        calendar: Calendar = .current
    ) -> [Scheduled] {
        var scheduled: [Scheduled] = items
            .filter { item in
                guard item.status == .open || item.status == .waiting,
                      item.timePrecision == .exact, let start = item.startAt,
                      start > now, start <= now.addingTimeInterval(aheadFor),
                      !KeepRemindingAnswers.isAnswered(item, in: answered) else { return false }
                return settings.level(for: NotificationGroup.of(item)) == .big
            }
            .map { item in
                let start = item.startAt!
                let showTime = showAt(item, start: start, rules: rules, calendar: calendar)
                // Snoozed: the server brings it back when the snooze is up.
                if let until = snoozed[item.id], until > now {
                    return Scheduled(card: itemCard(item, accent: accent, snoozedUntil: until),
                                     fireAt: max(showTime, until))
                }
                return Scheduled(card: itemCard(item, accent: accent), fireAt: max(showTime, now))
            }

        if settings.level(for: .sweep) == .big,
           let sweepAt = calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: now),
           now < sweepAt,
           var card = evening(items: items, at: sweepAt, planning: rules.planning, accent: accent, calendar: calendar) {
            card.staleAt = sweepAt.addingTimeInterval(eveningFor)
            card.endAt = card.staleAt
            scheduled.append(Scheduled(card: card, fireAt: sweepAt))
        }
        return Array(scheduled.sorted { $0.fireAt < $1.fireAt }.prefix(maxScheduled))
    }

    /// The evening check-in as a card: what got done, what's still open, tomorrow.
    static func evening(
        items: [Item], at date: Date, planning: SetupAnswers.Planning, accent: Int, calendar: Calendar = .current
    ) -> Card? {
        guard let sweep = NotificationPlanner.sweep(items: items, at: date, planning: planning, calendar: calendar)
        else { return nil }
        let rest = sweep.body.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("Tomorrow: ") }
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        let lines = (agenda.upcoming
            .first { group in tomorrow.map { calendar.isDate(group.day, inSameDayAs: $0) } ?? false }?
            .items.filter { Reminders.choice(for: $0, planning: planning, calendar: calendar).nightBefore } ?? [])
            .prefix(3)
            .map { item in
                let early = item.startAt.map { Reminders.isEarly($0, item: item, calendar: calendar) } ?? false
                return NotificationPlanner.line(for: item, at: date, calendar: calendar) + (early ? " · early start" : "")
            }
        return Card(
            key: "evening.\(NotificationPlanner.dayKey(date, calendar: calendar))",
            attributes: WaitCardAttributes(itemID: "", kind: .evening, accent: accent),
            state: .init(title: sweep.title, subtitle: rest.first ?? "", startsAt: 0, lines: Array(lines)),
            staleAt: date, endAt: date)
    }
}

/// Starts, updates and ends the real cards. iOS only lets the app start one while it's
/// open; ending and updating work any time. (The server can start them by push too.)
@MainActor
final class LiveCards {
    static let shared = LiveCards()

    /// Cards already shown, by key, until they'd have ended. A card I swiped away stays away.
    private let shownKey = "liveCardsShown"

    func refresh(items: [Item], now: Date = Date()) {
        let wanted = ActivityAuthorizationInfo().areActivitiesEnabled
            ? LiveCardPlan.cards(
                items: items, settings: .current(), rules: .standard, now: now,
                answered: KeepRemindingAnswers.answered(), snoozed: Self.snoozes(now: now),
                accent: Int(ThemeSettings.shared.light.primary))
            : []
        var shown = (UserDefaults.standard.dictionary(forKey: shownKey) as? [String: Double] ?? [:])
            .filter { $0.value > now.timeIntervalSince1970 }

        let running = Activity<WaitCardAttributes>.activities
        for activity in running {
            let match = wanted.first { $0.attributes.itemID == activity.attributes.itemID && $0.attributes.kind == activity.attributes.kind }
            if let match {
                // Started by the server while I was away: it counts as shown.
                shown[match.key] = match.endAt.timeIntervalSince1970
                if match.state != activity.content.state {
                    Task { await activity.update(ActivityContent(state: match.state, staleDate: match.staleAt)) }
                }
            } else {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }

        for card in wanted where shown[card.key] == nil {
            let isRunning = running.contains {
                $0.attributes.itemID == card.attributes.itemID && $0.attributes.kind == card.attributes.kind
            }
            guard !isRunning else { continue }
            do {
                _ = try Activity.request(
                    attributes: card.attributes,
                    content: ActivityContent(state: card.state, staleDate: card.staleAt))
                shown[card.key] = card.endAt.timeIntervalSince1970
                TipLog.markUsed(.bigCards)
            } catch {
                // Not open right now, or cards are off in Settings: the notification still comes.
                print("wait.: no big card for \(card.key): \(error)")
            }
        }
        UserDefaults.standard.set(shown, forKey: shownKey)

        // The rest of the next day goes to the server, which starts each card at its
        // time while the app is closed.
        let later = ActivityAuthorizationInfo().areActivitiesEnabled
            ? LiveCardPlan.upcoming(
                items: items, settings: .current(), rules: .standard, now: now,
                answered: KeepRemindingAnswers.answered(), snoozed: Self.snoozes(now: now),
                accent: Int(ThemeSettings.shared.light.primary))
                .filter { shown[$0.card.key] == nil }
            : []
        upload(later)
    }

    private static let snoozesKey = "liveCardSnoozes"

    /// Item id → when its snooze is (or was) up. Kept a couple of hours after, so the
    /// card that came back keeps its own key and isn't started twice.
    static func snoozes(now: Date = Date()) -> [String: Date] {
        ((UserDefaults.standard.dictionary(forKey: snoozesKey) as? [String: Double]) ?? [:])
            .compactMapValues { $0 > now.timeIntervalSince1970 - 2 * 3600 ? Date(timeIntervalSince1970: $0) : nil }
    }

    /// "Snooze": the card goes away now and comes back in 10 minutes, same buttons.
    private static func snooze(itemID: String) async {
        guard let item = await MainActor.run(body: { ItemStore.shared.items.first(where: { $0.id == itemID }) }) else { return }
        let until = Date().addingTimeInterval(LiveCardPlan.snoozeFor)
        var saved = snoozes().mapValues(\.timeIntervalSince1970)
        saved[item.id] = until.timeIntervalSince1970
        UserDefaults.standard.set(saved, forKey: snoozesKey)
        // Ends the card, and tells the server to start it again when the snooze is up.
        let hasServer = await MainActor.run { () -> Bool in
            LiveCards.shared.refresh(items: ItemStore.shared.items)
            return LiveCards.shared.startToken != nil
        }
        // The server can't start cards on this phone: a plain buzz instead.
        guard !hasServer else { return }
        let content = UNMutableNotificationContent()
        content.title = item.title
        let time = item.startAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? ""
        content.body = item.startAt.map { $0 <= Date() ? "Now · \(time)" : "Snoozed · \(time)" } ?? "Snoozed"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = item.kind == .plan ? NotificationCategory.before(item).rawValue : NotificationCategory.due.rawValue
        content.userInfo = ["source": "item", "itemID": item.id]
        // Not "wait.": re-planning notifications leaves it alone.
        let request = UNNotificationRequest(
            identifier: "card.snooze.\(item.id)", content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: LiveCardPlan.snoozeFor, repeats: false))
        try? await UNUserNotificationCenter.current().add(request)
    }

    // MARK: - The server's copy

    struct Upload: Encodable, Equatable {
        struct Card: Encodable, Equatable {
            let key: String
            let fireAt: Double
            let staleAt: Double
            let endAt: Double
            let attributes: WaitCardAttributes
            let state: WaitCardAttributes.ContentState
        }
        let token: String?
        let sandbox: Bool
        let cards: [Card]
    }

    /// Apple's address for starting cards on this phone.
    private(set) var startToken: String?
    private var lastUpload: Upload?
    private var watching = false

    /// At launch: get the address and send it with the cards.
    func watchStartToken() {
        guard !watching else { return }
        watching = true
        Task {
            for await data in Activity<WaitCardAttributes>.pushToStartTokenUpdates {
                startToken = data.map { String(format: "%02x", $0) }.joined()
                refresh(items: ItemStore.shared.items)
            }
        }
    }

    private func upload(_ scheduled: [LiveCardPlan.Scheduled]) {
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        let upload = Upload(
            token: startToken,
            sandbox: sandbox,
            cards: scheduled.map {
                Upload.Card(key: $0.card.key, fireAt: $0.fireAt.timeIntervalSince1970,
                            staleAt: $0.card.staleAt.timeIntervalSince1970,
                            endAt: $0.card.endAt.timeIntervalSince1970,
                            attributes: $0.card.attributes, state: $0.card.state)
            })
        // Nothing new, or nothing ever: no need to ask the server.
        guard upload != lastUpload, startToken != nil || !upload.cards.isEmpty else { return }
        lastUpload = upload
        Task {
            if !(await Friends.shared.uploadCards(upload)) { lastUpload = nil }
        }
    }

    /// A button on a card was tapped: do what the notification button does, then the
    /// card goes away (the evening one, and any whose item changed).
    static func handle(itemID: String, action: String) async {
        if action == WaitCardButtons.snooze {
            await snooze(itemID: itemID)
            return
        }
        await MainActor.run {
            if itemID.isEmpty {
                for activity in Activity<WaitCardAttributes>.activities where activity.attributes.kind == .evening {
                    Task { await activity.end(nil, dismissalPolicy: .immediate) }
                }
                return
            }
            NotificationManager.shared.apply(action: action, itemID: itemID)
            LiveCards.shared.refresh(items: ItemStore.shared.items)
        }
    }
}
