import Foundation
import UserNotifications

/// How loud wait.'s notifications are: Demure, Dynamic or Loud, then any row changed in
/// Customize. Each kind of thing is Quiet (no sound, waits in the notification summary),
/// Normal, or Big card (gets through Focus now; a live lock-screen card later).
enum NotificationStyle: String, Codable, CaseIterable, Identifiable {
    case demure, dynamic, loud
    var id: String { rawValue }

    var title: String {
        switch self {
        case .demure: return "Demure"
        case .dynamic: return "Dynamic"
        case .loud: return "Loud"
        }
    }

    var tagline: String {
        switch self {
        case .demure: return "Just the basics"
        case .dynamic: return "Big when it matters"
        case .loud: return "Your day on your face"
        }
    }

    var detail: String {
        switch self {
        case .demure: return "Plain notifications, nothing stays. For people who hate pings."
        case .dynamic: return "Must-dos get a big countdown card on your lock screen. The rest stays small."
        case .loud: return "Plans, must-dos and the evening check-in get big cards on your lock screen."
        }
    }

    /// What each kind of thing gets with this style, before any change in Customize.
    func level(for group: NotificationGroup) -> NotificationLevel {
        switch (self, group) {
        case (.demure, _): return .normal
        case (.dynamic, .must): return .big
        case (.dynamic, .habit): return .quiet
        case (.dynamic, _): return .normal
        case (.loud, .todo), (.loud, .habit): return .normal
        case (.loud, _): return .big
        }
    }
}

enum NotificationLevel: String, Codable, CaseIterable, Identifiable {
    case quiet, normal, big
    var id: String { rawValue }

    var title: String {
        switch self {
        case .quiet: return "Quiet"
        case .normal: return "Normal"
        case .big: return "Big card"
        }
    }
}

/// The kinds of things in Customize.
enum NotificationGroup: String, Codable, CaseIterable, Identifiable {
    case must, plan, todo, habit, brief, sweep
    var id: String { rawValue }

    var title: String {
        switch self {
        case .must: return "Must-dos"
        case .plan: return "Plans"
        case .todo: return "To-dos with a time"
        case .habit: return "Habits"
        case .brief: return "Morning brief"
        case .sweep: return "Evening check-in"
        }
    }

    var detail: String {
        switch self {
        case .must: return "Bills, appointments, can't-miss"
        case .plan: return "Dinner, dates, classes"
        case .todo: return "Dishes at 3"
        case .habit: return "Gym, vitamins, reading"
        case .brief: return "Today at a glance"
        case .sweep: return "Today, then tomorrow"
        }
    }

    /// Which row an item's reminders follow.
    static func of(_ item: Item) -> NotificationGroup {
        if item.importance == .must || item.firmness == .locked { return .must }
        return item.kind == .plan ? .plan : .todo
    }
}

/// My style and my changes to it, on this phone.
struct NotificationSettings: Codable, Equatable {
    static let key = "notificationSettings"

    var style: NotificationStyle = .dynamic
    /// Rows I changed in Customize.
    var changes: [NotificationGroup: NotificationLevel] = [:]

    /// The rows set to Big card.
    var bigGroups: Set<NotificationGroup> {
        Set(NotificationGroup.allCases.filter { level(for: $0) == .big })
    }

    func level(for group: NotificationGroup) -> NotificationLevel {
        changes[group] ?? style.level(for: group)
    }

    /// Picking a style starts Customize over from it.
    mutating func pick(_ style: NotificationStyle) {
        self.style = style
        changes = [:]
    }

    mutating func set(_ level: NotificationLevel, for group: NotificationGroup) {
        changes[group] = level == style.level(for: group) ? nil : level
    }

    static func current(_ defaults: UserDefaults = .standard) -> NotificationSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(NotificationSettings.self, from: data) else { return .init() }
        return settings
    }

    static func save(_ settings: NotificationSettings, _ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(settings), forKey: key)
    }

    /// How loud a notification of this level is.
    static func apply(_ level: NotificationLevel, to content: UNMutableNotificationContent) {
        switch level {
        case .quiet:
            content.sound = nil
            content.interruptionLevel = .passive
        case .normal:
            content.sound = .default
            content.interruptionLevel = .active
        case .big:
            content.sound = .default
            content.interruptionLevel = .timeSensitive
        }
    }
}
