import Foundation

/// When my schedules have me busy. Pure logic, unit-tested.
enum Schedules {
    /// One stretch of work or school.
    struct Block: Equatable {
        let scheduleId: String
        let name: String
        let area: Item.Area
        let start: Date
        let end: Date
    }

    /// The hours a schedule has on one day, from its own rules (minutes; may run past midnight).
    static func hours(_ schedule: Schedule, on day: Date, calendar: Calendar) -> [(start: Int, end: Int)] {
        let key = Habits.dayKey(day, calendar: calendar)
        // Removed: its past stays, nothing from the day it ended (W4).
        if let ended = schedule.endedOn, key >= ended { return [] }
        let dated = schedule.shifts.filter { $0.day == key }
        if !dated.isEmpty { return dated.map { ($0.start, $0.end) } }
        if schedule.offDays.contains(key) { return [] }
        switch schedule.kind {
        case .changing:
            return []
        case .weekly:
            let weekday = calendar.component(.weekday, from: day)
            return schedule.week.filter { $0.weekday == weekday }.map { ($0.start, $0.end) }
        case .rotation:
            guard let rotation = schedule.rotation, isOn(rotation, day: day, calendar: calendar) else { return [] }
            return [(rotation.start, rotation.end)]
        }
    }

    /// Whether a rotation has me on that day.
    static func isOn(_ rotation: Schedule.Rotation, day: Date, calendar: Calendar) -> Bool {
        guard rotation.on > 0, let first = Habits.date(fromKey: rotation.startDay, calendar: calendar) else { return false }
        let cycle = rotation.on + max(rotation.off, 0)
        let today = calendar.startOfDay(for: day)
        let index: Int
        switch rotation.unit {
        case .days:
            index = calendar.dateComponents([.day], from: first, to: today).day ?? 0
        case .weeks:
            let days = calendar.dateComponents([.day], from: first, to: today).day ?? 0
            index = Int((Double(days) / 7).rounded(.down))
        case .months:
            // Whole months since the start: Dec 1 – Dec 31 is month 0, Jan 1 starts month 1.
            index = calendar.dateComponents([.month], from: first, to: today).month ?? 0
        }
        let position = ((index % cycle) + cycle) % cycle
        return position < rotation.on
    }

    /// Every stretch overlapping [from, to), across all schedules (a night shift that
    /// started the evening before counts).
    static func blocks(_ schedules: [Schedule], from: Date, to: Date, calendar: Calendar) -> [Block] {
        guard to > from else { return [] }
        var result: [Block] = []
        var day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: from)) ?? from
        while day < to {
            for schedule in schedules where schedule.deletedAt == nil {
                for hours in hours(schedule, on: day, calendar: calendar) {
                    guard let start = calendar.date(byAdding: .minute, value: hours.start, to: day) else { continue }
                    let endMinutes = hours.end > hours.start ? hours.end : hours.end + 24 * 60
                    guard let end = calendar.date(byAdding: .minute, value: endMinutes, to: day),
                          end > from, start < to else { continue }
                    result.append(Block(scheduleId: schedule.id, name: schedule.name, area: schedule.area, start: start, end: end))
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result.sorted { $0.start < $1.start }
    }

    /// The first stretch a plan from `start` to `end` lands on, if any.
    static func overlap(_ schedules: [Schedule], start: Date, end: Date?, calendar: Calendar) -> Block? {
        let end = max(end ?? start.addingTimeInterval(30 * 60), start.addingTimeInterval(60))
        return blocks(schedules, from: start, to: end, calendar: calendar).first
    }

    // MARK: - Words

    /// "9 AM – 5 PM", "7 PM – 7 AM"
    static func clock(_ start: Int, _ end: Int) -> String {
        "\(Rhythm.clock(start % (24 * 60))) – \(Rhythm.clock(end % (24 * 60)))"
    }

    private static let dayLetters = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// "Mon–Fri 9 AM – 5 PM", "Mon, Wed 10 AM – 2 PM; Fri 9 AM – 12 PM", "4 days on, 3 off · 7 AM – 7 PM".
    static func summary(_ schedule: Schedule) -> String {
        switch schedule.kind {
        case .changing:
            return schedule.shifts.isEmpty ? "Changes week to week" : "Changes week to week · \(schedule.shifts.count) shifts"
        case .rotation:
            guard let r = schedule.rotation else { return "Rotation" }
            let unit = r.unit.rawValue
            return "\(r.on) \(r.on == 1 ? String(unit.dropLast()) : unit) on, \(r.off) off · \(clock(r.start, r.end))"
        case .weekly:
            guard !schedule.week.isEmpty else { return "No days yet" }
            // Group days that share hours: "Mon–Fri 9 AM – 5 PM".
            var groups: [(hours: String, days: [Int])] = []
            for day in schedule.week.sorted(by: { order($0.weekday) < order($1.weekday) }) {
                let hours = clock(day.start, day.end)
                if let i = groups.firstIndex(where: { $0.hours == hours }) {
                    groups[i].days.append(day.weekday)
                } else {
                    groups.append((hours, [day.weekday]))
                }
            }
            return groups.map { "\(days($0.days)) \($0.hours)" }.joined(separator: "; ")
        }
    }

    /// Monday first.
    static func order(_ weekday: Int) -> Int { (weekday + 5) % 7 }

    /// [2,3,4,5,6] → "Mon–Fri"; [2,4] → "Mon, Wed".
    static func days(_ weekdays: [Int]) -> String {
        let sorted = Array(Set(weekdays)).sorted { order($0) < order($1) }
        let positions = sorted.map(order)
        if sorted.count >= 3, positions.last! - positions.first! == sorted.count - 1 {
            return "\(dayLetters[sorted.first! - 1])–\(dayLetters[sorted.last! - 1])"
        }
        return sorted.map { dayLetters[$0 - 1] }.joined(separator: ", ")
    }
}

extension Schedules {
    /// Work and school stretches as stand-in plans, so picking free times (Slotting,
    /// work sessions) goes around them. Never saved.
    static func busyItems(_ schedules: [Schedule], from: Date, to: Date, calendar: Calendar) -> [Item] {
        blocks(schedules, from: from, to: to, calendar: calendar).map { block in
            var item = Item(title: block.name)
            item.id = "schedule-\(block.scheduleId)-\(Int(block.start.timeIntervalSince1970))"
            item.kind = .plan
            item.firmness = .locked
            item.timePrecision = .exact
            item.startAt = block.start
            item.endAt = block.end
            return item
        }
    }
}

extension Schedules {
    /// "💼 34 hours this week · 5 shifts · Off Wed and Sun" (38.2): one area's stretches
    /// in the 7 days from `weekStart`.
    struct WeekTotal: Equatable {
        var minutes: Int
        var shifts: Int
        /// Weekdays (1 = Sunday) with nothing, Monday first.
        var offWeekdays: [Int]
        /// The earliest start before 7 AM, if any: "Saturday is an early one".
        var earlyDay: Date?
    }

    static func weekTotal(_ schedules: [Schedule], area: Item.Area, weekStart: Date, calendar: Calendar) -> WeekTotal {
        let start = calendar.startOfDay(for: weekStart)
        var total = WeekTotal(minutes: 0, shifts: 0, offWeekdays: [], earlyDay: nil)
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let hours = schedules
                .filter { $0.deletedAt == nil && $0.area == area }
                .flatMap { Self.hours($0, on: day, calendar: calendar) }
            if hours.isEmpty {
                total.offWeekdays.append(calendar.component(.weekday, from: day))
                continue
            }
            for h in hours {
                total.shifts += 1
                total.minutes += h.end > h.start ? h.end - h.start : h.end + 24 * 60 - h.start
                if h.start < 7 * 60, total.earlyDay == nil { total.earlyDay = day }
            }
        }
        total.offWeekdays.sort { order($0) < order($1) }
        return total
    }

    /// "34 hours" / "7½ hours"
    static func hoursText(_ minutes: Int) -> String {
        let whole = minutes / 60, half = minutes % 60 >= 30
        let text = half ? "\(whole)½" : "\(whole)"
        return whole == 1 && !half ? "1 hour" : "\(text) hours"
    }

    /// "Off Wed and Sun", "Off Sun", "" when nothing is off or everything is.
    static func offText(_ weekdays: [Int]) -> String {
        guard !weekdays.isEmpty, weekdays.count < 7 else { return "" }
        let names = weekdays.map { dayLetters[$0 - 1] }
        if names.count == 1 { return "Off \(names[0])" }
        return "Off \(names.dropLast().joined(separator: ", ")) and \(names.last!)"
    }
}
