import CoreMotion
import Foundation
import SwiftUI
#if canImport(AlarmKit)
import ActivityKit
import AlarmKit
import AppIntents
#endif

/// Real alarms (iOS 26 and later): they ring through silent mode and Focus, with
/// wait.'s own sound so it's clearly not my everyday alarm.
enum WakeAlarms {
    /// In the app bundle (Resources).
    static let soundName = "wake.wav"
    /// The alarms wait. has set: id → "time|title", so only what changed is redone.
    private static let savedKey = "wakeAlarmIds"

    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    enum Permission { case allowed, denied, unknown, unsupported }

    static func permission() -> Permission {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized: return .allowed
            case .denied: return .denied
            default: return .unknown
            }
        }
        #endif
        return .unsupported
    }

    /// Asks once; true when wait. may set alarms.
    static func requestPermission() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            if AlarmManager.shared.authorizationState == .authorized { return true }
            let state = try? await AlarmManager.shared.requestAuthorization()
            return state == .authorized
        }
        #endif
        return false
    }

    /// Makes the alarms on the phone exactly these. Keeps the ones already right
    /// (so one that's ringing isn't restarted), cancels the rest.
    static func set(_ wanted: [(at: Date, title: String, quick: Bool)]) async {
        #if canImport(AlarmKit)
        guard #available(iOS 26.0, *), AlarmManager.shared.authorizationState == .authorized else { return }
        let manager = AlarmManager.shared
        var saved = UserDefaults.standard.dictionary(forKey: savedKey) as? [String: String] ?? [:]
        let keys = wanted.map { key($0.at, $0.title, $0.quick) }

        // Anything of ours that isn't wanted anymore (or that I don't know about).
        let onPhone = (try? manager.alarms.map(\.id)) ?? []
        for id in onPhone where !keys.contains(saved[id.uuidString] ?? "") {
            try? manager.cancel(id: id)
            saved[id.uuidString] = nil
        }
        let live = Set(onPhone.map(\.uuidString))
        saved = saved.filter { live.contains($0.key) }

        for alarm in wanted where !saved.values.contains(key(alarm.at, alarm.title, alarm.quick)) {
            let id = UUID()
            do {
                try await schedule(id: id, at: alarm.at, title: alarm.title, quick: alarm.quick)
                saved[id.uuidString] = key(alarm.at, alarm.title, alarm.quick)
            } catch {
                print("wait.: couldn't set a wake-up alarm: \(error)")
            }
        }
        UserDefaults.standard.set(saved, forKey: savedKey)
        #endif
    }

    private static func key(_ date: Date, _ title: String, _ quick: Bool) -> String {
        "\(Int(date.timeIntervalSince1970))|\(title)\(quick ? "|quick" : "")"
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func schedule(id: UUID, at date: Date, title: String, quick: Bool) async throws {
        // 41.4: I'm up and 5 more min. A quick alarm: I'm up ends it, right there.
        // With Stay with me: I'm up opens the check-ins, and Stop is 5 more min.
        let upButton = AlarmButton(text: "I'm up", textColor: .white, systemImageName: "sun.max.fill")
        let snoozeButton = AlarmButton(text: "5 more min", textColor: .white, systemImageName: "zzz")
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: title),
            stopButton: quick ? upButton : snoozeButton,
            secondaryButton: quick ? snoozeButton : upButton,
            secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<WakeAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: WakeAlarmMetadata(),
            tintColor: Color(red: 1.0, green: 0.62, blue: 0.2))
        let configuration = AlarmManager.AlarmConfiguration<WakeAlarmMetadata>(
            schedule: .fixed(date),
            attributes: attributes,
            stopIntent: RingAgainIntent(),
            secondaryIntent: quick ? SnoozeWakeIntent() as any LiveActivityIntent : OpenWakeChatIntent(),
            sound: .named(soundName))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
    }
    #endif
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct WakeAlarmMetadata: AlarmMetadata {}

/// "I'm up" on the alarm: opens the wake-up chat.
@available(iOS 26.0, *)
struct OpenWakeChatIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Open the wake-up chat"
    static var openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.showsWakeChat = true
        return .result()
    }
}
#endif

#if canImport(AlarmKit)
/// "5 more min" on a quick alarm: quiet for 5 minutes, then it rings again.
@available(iOS 26.0, *)
struct SnoozeWakeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "5 more minutes"
    static var openAppWhenRun = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await WakeUpCenter.shared.alarmSnoozed()
        return .result()
    }
}

/// Stop on the alarm. A quick alarm: that's I'm up, done. With Stay with me it reads
/// "5 more min": it doesn't count as being up, so it rings again in 5 minutes unless
/// I answer first.
@available(iOS 26.0, *)
struct RingAgainIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "I'm up, or 5 more minutes"
    static var openAppWhenRun = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await WakeUpCenter.shared.alarmStopped()
        return .result()
    }
}
#endif

/// Steps since the alarm: walking around means I'm up, so it checks in less often.
enum WakeSteps {
    private static let pedometer = CMPedometer()

    static func since(_ date: Date) async -> Int? {
        guard CMPedometer.isStepCountingAvailable() else { return nil }
        return await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: date, to: Date()) { data, _ in
                continuation.resume(returning: data?.numberOfSteps.intValue)
            }
        }
    }
}
