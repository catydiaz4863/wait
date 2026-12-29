import Foundation
import UIKit

/// My settings, in my account, so a new phone (or a second one) gets them when I sign in
/// (S2): the theme, how I plan, my setup answers, notification style, quiet hours, wake-up
/// defaults, My places, the calendar's look, tips I've already seen, and the rest below.
///
/// Only the keys listed here travel. Things that belong to this phone stay: which of its
/// calendars to show, the backup's key, test mode, notifications already planned, caches.
/// The newest change wins, like the rest of the backup. The server keeps one copy and
/// never reads it (backend/src/account.ts).
@MainActor
final class SettingsBackup {
    static let shared = SettingsBackup()

    /// Settings that go both ways between my phones.
    nonisolated static let keys: [String] = [
        // Setup and how I plan
        "setupDone", "setupNotificationsOff", "setupAnswers", "setupMemoryId", "onboardingSeen", "nameStepDone",
        "areasOn", "areaFilter", "calendarAreaFilter", "dayHoursSet", "dayStart", "dayEnd", "whenCantGo",
        "asksBeforeMovingAgain", "learnFromChats", "aiConsent", "aiConsentAsked", "sendCrashReports",
        // Notifications and wake-ups
        "notificationSettings", "challengeRemindersOff", "appBadge.on", "keepRemindingAnswered",
        "wakeUpMinutes", "wakeUpStayMinutes", "wakeUpStrictness", "wakeUpAnswers", "wakeUpOffers", "wakeStayHeadsUpSeen",
        // Work and school
        "scheduleNightBefore", "scheduleEarlyWake", "scheduleAskNext", "scheduleAddDays", "scheduleNotYet",
        "scheduleWakeDeclined",
        // Look and voice
        "themeName", "themeMoreContrast", "themeAppearance", "voiceEngine",
        // Places
        "myPlaces", "mapsApp", "locationLevel",
        // Ideas, free time, the wrap
        "ideasShow", "ideasOn", "ideasOffMoods", "ideasAlways", "freeTime.calendarCounts", "freeTime.compare",
        "wrapFrequency", "wrapShowFriends", "circleLists", "dismissedInsights", "offersAnswered",
        // Calendar and lists
        "calendarMode", "calendarHourHeight", "calendarFitsDay", "calendarMyHours", "calendarMyHoursStart",
        "calendarMyHoursEnd", "seeWithDays", "listsSort", "listsFirst", "listsOrder", "listsFolded",
        // Tips and what's new already seen, so a new phone doesn't show them again
        "whatsNewSeen", "tipLog", "calendarPinchHintSeen", "calendarTapHintSeen", "calendarScheduleTipSeen",
        "editorSayItTipClosed", "hoursCardSeen", "seeWithPinchHintSeen",
    ]

    /// Only brought to a phone that has none yet (a new phone): my wake-ups. A second phone
    /// I already use keeps its own, so two phones don't both ring.
    nonisolated static let newPhoneOnly: [String] = ["wakeUps"]

    private let defaults: UserDefaults
    private static let changedAtKey = "settingsBackup.changedAt"
    private static let lastKey = "settingsBackup.last"
    private var watching: NSObjectProtocol?
    private var debounce: Task<Void, Never>?
    /// Writing a copy from the account: those changes aren't mine to send back.
    private var applying = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// When my settings last changed on this phone (or came from the account).
    private var changedAt: Date? {
        get { defaults.object(forKey: Self.changedAtKey) as? Date }
        set { defaults.set(newValue, forKey: Self.changedAtKey) }
    }

    // MARK: - Watching for changes

    /// Once, at launch: any change to a listed setting goes up a few seconds later.
    func start() {
        guard watching == nil else { return }
        watching = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { SettingsBackup.shared.changedSoon() }
        }
        Task { await pull() }
    }

    private func changedSoon() {
        guard !applying else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await noteChange()
        }
    }

    /// Sends my settings if any listed one is different from the last copy.
    private func noteChange() async {
        // Signed out, or signing in right now (pull decides then): nothing to send.
        guard !ItemStore.shared.isTesting, SyncService.shared.config != nil else { return }
        let now = snapshot()
        if let last = defaults.data(forKey: Self.lastKey).flatMap(Self.decode),
           (last as NSDictionary).isEqual(to: now) { return }
        defaults.set(Self.encode(now), forKey: Self.lastKey)
        changedAt = Date()
        await push()
    }

    // MARK: - Talking to the account

    private struct Copy: Codable {
        let data: String?
        let updatedAt: String?
    }

    /// Asks the account for its copy: a newer one replaces mine, an older one gets mine.
    /// Right after signing in, `host` and `token` are given before the backup is set up, so
    /// a new phone has my setup before Home shows (no setup questions again).
    func pull(host: URL? = nil, token: String? = nil) async {
        guard !ItemStore.shared.isTesting else { return }
        guard let base = host ?? SyncService.shared.config?.baseURL,
              let key = token ?? SyncService.shared.config?.token else { return }
        var request = URLRequest(url: base.appendingPathComponent("v1/settings"))
        request.timeoutInterval = 8
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let copy = try? JSONDecoder().decode(Copy.self, from: data) else { return }

        let theirs = copy.updatedAt.flatMap(SyncWire.date(from:))
        let mine = changedAt
        if let encoded = copy.data, let theirs, mine.map({ theirs > $0 }) ?? true,
           let bytes = Data(base64Encoded: encoded), let settings = Self.decode(bytes) {
            apply(settings, at: theirs)
            return
        }
        // Nothing in the account yet, or mine is newer: send mine.
        let sending = mine ?? Date()
        if mine == nil {
            changedAt = sending
            defaults.set(Self.encode(snapshot()), forKey: Self.lastKey)
        }
        if theirs.map({ sending > $0 }) ?? true {
            await push(host: base, token: key)
        }
    }

    private func push(host: URL? = nil, token: String? = nil) async {
        guard let base = host ?? SyncService.shared.config?.baseURL,
              let key = token ?? SyncService.shared.config?.token,
              let changedAt, let bytes = Self.encode(snapshot()) else { return }
        var request = URLRequest(url: base.appendingPathComponent("v1/settings"))
        request.httpMethod = "PUT"
        request.timeoutInterval = 20
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(
            Copy(data: bytes.base64EncodedString(), updatedAt: SyncWire.string(from: changedAt)))
        _ = try? await URLSession.shared.data(for: request)
    }

    // MARK: - Applying a copy

    private func apply(_ settings: [String: Any], at date: Date) {
        applying = true
        defer { applying = false }
        for key in Self.keys {
            if let value = settings[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        var newWakeUps = false
        for key in Self.newPhoneOnly where defaults.object(forKey: key) == nil {
            if let value = settings[key] {
                defaults.set(value, forKey: key)
                newWakeUps = true
            }
        }
        defaults.set(Self.encode(snapshot()), forKey: Self.lastKey)
        changedAt = date
        // The few places that keep a setting in memory pick up the new one.
        ThemeSettings.shared.reload()
        Chrome.applyMode(ThemeSettings.shared.mode)
        Chrome.apply()
        if newWakeUps { WakeUpCenter.shared.reload() }
        NotificationScheduler.shared.reschedule(items: ItemStore.shared.items)
    }

    /// Signing in to a different account: its settings come from its own copy.
    func forget() {
        defaults.removeObject(forKey: Self.changedAtKey)
        defaults.removeObject(forKey: Self.lastKey)
    }

    // MARK: - Encoding

    private func snapshot() -> [String: Any] {
        var settings: [String: Any] = [:]
        for key in Self.keys + Self.newPhoneOnly {
            if let value = defaults.object(forKey: key) { settings[key] = value }
        }
        return settings
    }

    nonisolated static func encode(_ settings: [String: Any]) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
    }

    nonisolated static func decode(_ data: Data) -> [String: Any]? {
        (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }
}
