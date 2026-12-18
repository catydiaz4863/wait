import Foundation

/// How a work or school schedule looks on my calendar (38.7, 38.8). Every color comes
/// from the theme, so it always matches and follows a theme change. Work is the boldest
/// thing on the calendar; school is the same family, softer. Pure, unit-tested.
enum ScheduleLook: String, CaseIterable, Identifiable, Codable {
    case bold, strong, bright, contrast, soft

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bold: "Bold"
        case .strong: "Strong"
        case .bright: "Bright"
        case .contrast: "Contrast"
        case .soft: "Soft"
        }
    }

    /// Solid looks have their words in the background color; soft ones are a light fill
    /// with a stripe down the side.
    var isSolid: Bool { self != .soft }

    /// The look I picked, or the default: work Bold, school Soft, and a second (or
    /// third) job Strong, so two jobs look different.
    static func of(_ schedule: Schedule, among schedules: [Schedule]) -> ScheduleLook {
        if let picked = schedule.color.flatMap(ScheduleLook.init(rawValue:)) { return picked }
        guard schedule.area == .work else { return .soft }
        let jobs = schedules
            .filter { $0.deletedAt == nil && $0.area == .work }
            .sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        let index = jobs.firstIndex { $0.id == schedule.id } ?? 0
        return [.bold, .strong, .contrast][index % 3]
    }
}
