import SwiftUI

/// The editor's Repeat choices. `kept` is a rule from the chat that isn't one of
/// these ("every 3 days until June"): it stays as it is unless I pick another.
enum RepeatOption: Hashable {
    case never, daily, weekdays, weekly, everyTwoWeeks, monthly, yearly, kept

    static let presets: [RepeatOption] = [.never, .daily, .weekdays, .weekly, .everyTwoWeeks, .monthly, .yearly]

    var label: String {
        switch self {
        case .never: return "Never"
        case .daily: return "Every day"
        case .weekdays: return "Weekdays"
        case .weekly: return "Every week"
        case .everyTwoWeeks: return "Every 2 weeks"
        case .monthly: return "Every month"
        case .yearly: return "Every year"
        case .kept: return "Custom"
        }
    }

    static func from(_ rule: RepeatRule?, start: Date?, calendar: Calendar = .current) -> RepeatOption {
        guard let rule else { return .never }
        guard rule.until == nil else { return .kept }
        let days = Set(rule.weekdays ?? [])
        switch (rule.unit, max(rule.every, 1)) {
        case (.day, 1): return .daily
        case (.week, 1): return days == [2, 3, 4, 5, 6] ? .weekdays : .weekly
        case (.week, 2): return .everyTwoWeeks
        case (.month, 1):
            let startDay = start.map { calendar.component(.day, from: $0) }
            return rule.monthDay == nil || rule.monthDay == startDay ? .monthly : .kept
        case (.year, 1): return .yearly
        default: return .kept
        }
    }
}

/// S M T W T F S toggles for weekly repeats. None picked: the day it's on.
struct WeekdayChips: View {
    @Binding var selection: Set<Int>

    var body: some View {
        let calendar = Calendar.current
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { weekday in
                let on = selection.contains(weekday)
                Button {
                    if on { selection.remove(weekday) } else { selection.insert(weekday) }
                    Haptics.tap()
                } label: {
                    Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(on ? Theme.primary : Theme.surfaceSecondary, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.outline))
                        .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[weekday - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
