import SwiftUI

/// The soft "hold to talk" hint: after about 30 seconds on Home with nothing going on,
/// a quiet line floats above the wait. button, then fades on its own. At most once a
/// day, and never again once hold-to-talk has been used a few times.
enum HoldHint {
    static let usesKey = "holdToTalkUses"
    static let shownDayKey = "holdHintShownDay"
    /// Holding this many times means it's learned: no more hints.
    static let learnedAfter = 3
    static let idle: Duration = .seconds(30)
    static let visible: Duration = .seconds(6)

    /// Hold-to-talk worked once more.
    static func noteUsed(_ defaults: UserDefaults = .standard) {
        defaults.set(defaults.integer(forKey: usesKey) + 1, forKey: usesKey)
    }

    static func canShow(now: Date, calendar: Calendar = .current, _ defaults: UserDefaults = .standard) -> Bool {
        guard defaults.integer(forKey: usesKey) < learnedAfter else { return false }
        return defaults.string(forKey: shownDayKey) != day(now, calendar)
    }

    static func noteShown(now: Date, calendar: Calendar = .current, _ defaults: UserDefaults = .standard) {
        defaults.set(day(now, calendar), forKey: shownDayKey)
    }

    /// What it says, by time of day.
    static func text(now: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: now) {
        case 5..<12: return "Hold to plan your day"
        case 12..<17: return "Hold to talk through your day"
        default: return "Hold to talk about today"
        }
    }

    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}

/// The hint itself: a small capsule with an arrow down to the button.
struct HoldHintBubble: View {
    let text: String

    var body: some View {
        VStack(spacing: 2) {
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.primary.opacity(0.85), in: Capsule())
            Image(systemName: "arrowtriangle.down.fill")
                .font(.caption2)
                .foregroundStyle(Theme.primary.opacity(0.85))
        }
        .opacity(0.9)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
