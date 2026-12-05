import Foundation

/// One month laid out as a calendar grid, plus what's on each day.
/// Pure logic, unit-tested; CalendarView only draws it.
struct MonthGrid {
    /// Midnight on the 1st.
    let month: Date
    /// Blank cells (nil) before the 1st, then every day of the month.
    let cells: [Date?]

    var days: [Date] { cells.compactMap { $0 } }

    init(containing date: Date, calendar: Calendar = .current) {
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let weekday = calendar.component(.weekday, from: start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7

        month = start
        cells = Array(repeating: nil, count: leading)
            + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    func shifted(by months: Int, calendar: Calendar = .current) -> MonthGrid {
        MonthGrid(containing: calendar.date(byAdding: .month, value: months, to: month) ?? month, calendar: calendar)
    }

    /// Single-letter weekday headers in the calendar's order ("S M T W T F S").
    static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Everything dated on each day of this month (ranges on every day they cover).
    /// Dropped, deleted and undated things are left out.
    func itemsByDay(_ items: [Item], calendar: Calendar = .current) -> [Date: [Item]] {
        guard let firstDay = days.first, let lastDay = days.last else { return [:] }
        var result: [Date: [Item]] = [:]

        for item in items where item.status != .dropped && item.deletedAt == nil {
            guard let span = item.daySpan(in: calendar) else { continue }
            var day = max(span.first, firstDay)
            let last = min(span.last, lastDay)
            while day <= last {
                result[day, default: []].append(item)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        for (day, list) in result {
            result[day] = list.sorted { $0.sortDate(in: calendar) < $1.sortDate(in: calendar) }
        }
        return result
    }
}
