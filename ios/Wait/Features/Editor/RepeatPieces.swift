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

/// When a repeat stops. Simple first: never; the rest when you need it.
enum RepeatEnd: Hashable {
    case never
    case afterMonths(Int)
    case onDate
    case afterTimes

    static let choices: [RepeatEnd] = [.never, .afterMonths(3), .onDate, .afterTimes]

    var label: String {
        switch self {
        case .never: return "Never"
        case .afterMonths(let months): return "After \(months) months"
        case .onDate: return "On a day"
        case .afterTimes: return "After a number of times"
        }
    }

    /// The last day it happens, or nil for never.
    /// `times` counts the first one too (10 times = the first + 9 more).
    static func until(_ choice: RepeatEnd, rule: RepeatRule, start: Date, date: Date, times: Int,
                      calendar: Calendar) -> Date? {
        switch choice {
        case .never:
            return nil
        case .afterMonths(let months):
            return calendar.date(byAdding: .month, value: months, to: calendar.startOfDay(for: start))
        case .onDate:
            return calendar.startOfDay(for: max(date, start))
        case .afterTimes:
            var open = rule
            open.until = nil
            guard times > 1 else { return calendar.startOfDay(for: start) }
            let last = Repeats.upcoming(open, after: start, count: times - 1, calendar: calendar).last ?? start
            return calendar.startOfDay(for: last)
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
