import Foundation

/// What "Can't go" (someone's event) or "Didn't go" (my own) does to it (36.6).
/// Only my own calendar changes: the host just sees my answer.
enum CantGo: String, CaseIterable, Identifiable {
    /// It stays on the calendar, crossed out, never on Home (the default).
    case keep
    /// It leaves the calendar right away.
    case remove
    /// A quick choice right by the button.
    case ask

    var id: String { rawValue }

    static let key = "whenCantGo"

    static var current: CantGo {
        get { UserDefaults.standard.string(forKey: key).flatMap(CantGo.init(rawValue:)) ?? .keep }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    /// When nobody's there to ask (an answer from a notification, or from another phone):
    /// "Ask every time" keeps it.
    static var keepsWithoutAsking: Bool { current != .remove }

    var title: String {
        switch self {
        case .keep: return "Keep it, crossed out"
        case .remove: return "Take it off"
        case .ask: return "Ask every time"
        }
    }

    var detail: String {
        switch self {
        case .keep: return "It stays on your Calendar, never on Home."
        case .remove: return "It leaves your Calendar right away."
        case .ask: return "A quick choice right by the button."
        }
    }
}
