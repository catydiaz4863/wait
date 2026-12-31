import Foundation
import Observation
import UIKit
import UserNotifications

/// Keeps wake-ups on this phone (they're about this phone's alarms, so they don't
/// sync), and turns them into alarms and check-in notifications.
@MainActor
@Observable
final class WakeUpCenter {
    static let shared = WakeUpCenter()

    nonisolated private static let savedKey = "wakeUps"
    private static let minutesKey = "wakeUpMinutes"
    /// How long Stay with me lasts when it's on (kept while it's off, for next time).
    private static let stayKey = "wakeUpStayMinutes"
    private static let strictnessKey = "wakeUpStrictness"
    private static let answersKey = "wakeUpAnswers"
    /// Check-in notifications ("Eyes open?"). Not "wait." so the planner leaves them be.
    static let promptPrefix = "wakeup."

    private(set) var wakes: [WakeUp] = WakeUpCenter.load()
    private let calendar = Calendar.current

    nonisolated init() {}

    /// Plans with a wake-up, for the planner ("Did you make it?", no repeat offers).
    nonisolated static func itemIds() -> Set<String> {
        Set(load().map(\.itemId))
    }

    /// How long the chat stays: 0 (Stay with me off) or the last length I picked.
    /// The old 20 and 30 minute choices (the old default) read as off (41.1).
    var lastMinutes: Int {
        guard UserDefaults.standard.object(forKey: Self.minutesKey) != nil else { return WakeUp.defaultMinutes }
        let saved = UserDefaults.standard.integer(forKey: Self.minutesKey)
        return saved == 0 || WakeUp.stayChoices.contains(saved) ? saved : WakeUp.defaultMinutes
    }

    /// The length Stay with me gets when it's turned on: 5 to start.
    var lastStay: Int {
        let saved = UserDefaults.standard.integer(forKey: Self.stayKey)
        if WakeUp.stayChoices.contains(saved) { return saved }
        let minutes = lastMinutes
        return minutes > 0 ? minutes : WakeUp.firstStay
    }

    /// How pushy and how I answer: the last ones I picked.
    var lastStrictness: WakeStrictness {
        UserDefaults.standard.string(forKey: Self.strictnessKey).flatMap(WakeStrictness.init(rawValue:)) ?? .regular
    }
    var lastAnswers: WakeAnswerStyle {
        UserDefaults.standard.string(forKey: Self.answersKey).flatMap(WakeAnswerStyle.init(rawValue:)) ?? .buttonsFirst
    }

    func saveDefaults(minutes: Int, strictness: WakeStrictness, answers: WakeAnswerStyle) {
        let minutes = WakeUp.clamped(minutes)
        UserDefaults.standard.set(minutes, forKey: Self.minutesKey)
        if minutes > 0 { UserDefaults.standard.set(minutes, forKey: Self.stayKey) }
        UserDefaults.standard.set(strictness.rawValue, forKey: Self.strictnessKey)
        UserDefaults.standard.set(answers.rawValue, forKey: Self.answersKey)
    }

    func wake(for itemId: String) -> WakeUp? { wakes.first { $0.itemId == itemId } }

    var active: WakeUp? { WakeUps.active(wakes, now: Date()) }

    // MARK: - Setting one up

    /// Sets (or changes) the wake-up for a plan. False when alarms aren't allowed.
    @discardableResult
    func set(for item: Item, wakeAt: Date? = nil, minutes: Int? = nil,
             strictness: WakeStrictness? = nil, answers: WakeAnswerStyle? = nil) async -> Bool {
        guard await WakeAlarms.requestPermission(),
              var wake = WakeUps.make(
                for: item, wakeAt: wakeAt, minutes: WakeUp.clamped(minutes ?? lastMinutes),
                strictness: strictness ?? lastStrictness, answers: answers ?? lastAnswers, calendar: calendar)
        else { return false }
        if let old = self.wake(for: item.id), old.startedAt != nil { return true }  // already going
        WakeUps.opening(&wake, calendar: calendar)
        saveDefaults(minutes: wake.minutes, strictness: wake.pushiness, answers: wake.answerStyle)
        wakes.removeAll { $0.itemId == item.id }
        wakes.append(wake)
        TipLog.markUsed(.wakeUps)
        await apply()
        return true
    }

    /// Signing out: the next person's mornings aren't this person's.
    func turnOffAll() async {
        wakes.removeAll()
        await apply()
    }

    func turnOff(_ itemId: String) async {
        wakes.removeAll { $0.itemId == itemId }
        await apply()
    }

    /// Lab: a practice wake-up a minute from now, to see and hear what it's like.
    @discardableResult
    func practice() async -> Bool {
        guard await WakeAlarms.requestPermission() else { return false }
        let now = Date()
        var wake = WakeUp(
            itemId: WakeUp.practiceId, title: "Practice wake-up",
            eventAt: now.addingTimeInterval(45 * 60), wakeAt: now.addingTimeInterval(60),
            minutes: lastMinutes == 0 ? 0 : 5, strictness: lastStrictness, answers: lastAnswers)
        WakeUps.opening(&wake, calendar: calendar)
        wakes.removeAll { $0.itemId == WakeUp.practiceId }
        wakes.append(wake)
        await apply()
        return true
    }

    // MARK: - The chat

    /// An answer from the chat or a notification. Cancels the alarms it makes
    /// unnecessary and sets up the next check-in (or says bye).
    @discardableResult
    func reply(_ text: String, now: Date = Date()) async -> WakeUps.Outcome? {
        guard var wake = WakeUps.active(wakes, now: now) else { return nil }
        let steps = await WakeSteps.since(wake.wakeAt)
        let outcome = WakeUps.reply(text, to: &wake, steps: steps, now: now, calendar: calendar)
        replace(wake)
        await apply(now: now)
        if case .tryAgain(let why) = outcome {
            // Answered from the lock screen: ask again right there.
            notify(id: "\(Self.promptPrefix)retry", title: wake.title, body: why, level: WakeUps.level(of: wake), in: 1)
        } else if case .finished = outcome, UIApplication.shared.applicationState != .active {
            notify(id: "\(Self.promptPrefix)bye", title: wake.title, body: "You're up. Go get 'em ✨", level: nil, in: 1)
        }
        return outcome
    }

    /// The alarm's Stop button: "I'm up" on a quick alarm (done), "5 more min" with
    /// Stay with me (only answering counts).
    func alarmStopped(now: Date = Date()) async {
        guard var wake = WakeUps.active(wakes, now: now.addingTimeInterval(60)),
              WakeUps.stopped(&wake, now: now) else { return }
        replace(wake)
        await apply(now: now)
    }

    /// "5 more min" on a quick alarm.
    func alarmSnoozed(now: Date = Date()) async {
        guard var wake = WakeUps.active(wakes, now: now.addingTimeInterval(60)),
              WakeUps.snoozed(&wake, now: now) else { return }
        replace(wake)
        await apply(now: now)
    }

    /// End (41.6): no more questions, no more alarms for this one.
    func end(now: Date = Date()) async {
        guard var wake = WakeUps.active(wakes, now: now) else { return }
        WakeUps.end(&wake, now: now)
        replace(wake)
        await apply(now: now)
    }

    // MARK: - Keeping up with plans

    /// After any change to items: moved plans move their alarm, gone ones lose it.
    func follow(_ items: [Item]) {
        // Test data isn't my real plans: leave my real wake-ups alone.
        guard !ItemStore.shared.isTesting else { return }
        let followed = WakeUps.follow(wakes, items: items, now: Date())
            .map { wake -> WakeUp in
                var wake = wake
                WakeUps.opening(&wake, calendar: calendar)
                return wake
            }
        guard followed != wakes else { return }
        wakes = followed
        Task { await apply() }
    }

    /// Re-sets every alarm and the next check-in notification from the saved wake-ups.
    func apply(now: Date = Date()) async {
        if !ItemStore.shared.isTesting {
            wakes = WakeUps.follow(wakes, items: ItemStore.shared.items, now: now)
        }
        save()
        let alarms = wakes.flatMap { wake in
            WakeUps.alarmTimes(for: wake, now: now).map { (at: $0, title: alarmTitle(wake), quick: wake.isQuick) }
        }
        await WakeAlarms.set(alarms)
        await scheduleCheckIns(now: now)
    }

    private func alarmTitle(_ wake: WakeUp) -> String {
        let time = wake.eventAt.formatted(date: .omitted, time: .shortened)
        return wake.itemId == WakeUp.practiceId
            ? "Practice · not your usual alarm"
            : "\(wake.title) at \(time) · not your usual alarm"
    }

    /// One notification per wake-up: the next question, at its time, with buttons
    /// or a reply box. (Silent in silent mode; the alarm is what makes noise.)
    private func scheduleCheckIns(now: Date) async {
        let center = UNUserNotificationCenter.current()
        let ours = await center.pendingNotificationRequests()
            .map(\.identifier).filter { $0.hasPrefix(Self.promptPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
        let delivered = await center.deliveredNotifications()
            .map(\.request.identifier).filter { $0.hasPrefix(Self.promptPrefix) }
        center.removeDeliveredNotifications(withIdentifiers: delivered)

        for wake in wakes where wake.finishedAt == nil {
            let at = wake.startedAt == nil ? wake.wakeAt : (wake.nextPromptAt ?? wake.wakeAt)
            guard let question = wake.messages.last(where: { !$0.fromMe }) else { continue }
            let seconds = max(at.timeIntervalSince(now), 1)
            notify(id: "\(Self.promptPrefix)\(wake.itemId)", title: wake.title, body: question.text,
                   level: WakeUps.level(of: wake), in: seconds)
        }
    }

    private func notify(id: String, title: String, body: String, level: WakeLevel?, in seconds: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.threadIdentifier = "wakeup"
        content.userInfo = ["source": "wakeup"]
        if let level {
            content.categoryIdentifier = (level == .tap ? NotificationCategory.wakeTap : .wakeType).rawValue
        }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(seconds, 1), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// My wake-ups came from my account to this new phone (SettingsBackup): set their alarms.
    func reload() {
        wakes = Self.load()
        Task { await apply() }
    }

    // MARK: - Saving

    private func replace(_ wake: WakeUp) {
        if let index = wakes.firstIndex(where: { $0.itemId == wake.itemId }) {
            wakes[index] = wake
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(wakes) {
            UserDefaults.standard.set(data, forKey: Self.savedKey)
        }
    }

    nonisolated private static func load() -> [WakeUp] {
        guard let data = UserDefaults.standard.data(forKey: savedKey),
              let wakes = try? JSONDecoder().decode([WakeUp].self, from: data) else { return [] }
        return wakes
    }
}
