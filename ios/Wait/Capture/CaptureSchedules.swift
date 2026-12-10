import Foundation

/// The schedule side of a capture: my work and school hours go up with short refs
/// ("s1") and the hours for the next two weeks, so "after work" means something;
/// "I work Mon–Fri 9 to 5" or a screenshot of my shifts comes back as changes.
/// Pure, unit-tested.

struct KnownSchedule: Encodable, Equatable {
    struct Day: Encodable, Equatable {
        /// "2026-12-10"
        var date: String
        /// ["07:00-19:00"]; empty = off.
        var hours: [String]
    }

    var ref: String
    var name: String
    var area: String
    var kind: String
    var summary: String
    var days: [Day]
}

struct ScheduleContext {
    var schedules: [String: Schedule] = [:]
    var wire: [KnownSchedule] = []

    static let maxSchedules = 10
    static let daysAhead = 14

    static func build(_ schedules: [Schedule], now: Date, calendar: Calendar) -> ScheduleContext {
        var context = ScheduleContext()
        let today = calendar.startOfDay(for: now)
        for (index, schedule) in schedules.filter({ $0.deletedAt == nil }).prefix(maxSchedules).enumerated() {
            let ref = "s\(index + 1)"
            context.schedules[ref] = schedule
            let days = (0..<daysAhead).compactMap { offset -> KnownSchedule.Day? in
                guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
                let hours = Schedules.hours(schedule, on: day, calendar: calendar).map {
                    "\(CaptureMapper.hhmm($0.start))-\(CaptureMapper.hhmm($0.end))"
                }
                return KnownSchedule.Day(date: Habits.dayKey(day, calendar: calendar), hours: hours)
            }
            context.wire.append(KnownSchedule(
                ref: ref, name: schedule.name, area: schedule.area.rawValue, kind: schedule.kind.rawValue,
                summary: Schedules.summary(schedule), days: days))
        }
        return context
    }
}

/// "My shifts this week are…" from the backend.
struct ScheduleActionWire: Decodable, Equatable {
    enum Kind: String, Decodable { case create, update, shifts }

    struct Day: Decodable, Equatable {
        var day: String
        var start: String
        var end: String
    }

    struct Rotation: Decodable, Equatable {
        var on: Int
        var off: Int
        var unit: String
        var startDay: String
        var start: String
        var end: String
    }

    struct Shift: Decodable, Equatable {
        var date: String
        var start: String
        var end: String
    }

    var type: Kind
    var scheduleRef: String
    var name: String
    var area: String
    var kind: String
    var week: [Day]
    var rotation: Rotation?
    var shifts: [Shift]
    var offDays: [String]
}

/// A schedule a capture made or changed. Undo puts it back (or deletes a new one).
struct ScheduleChange: Identifiable, Equatable {
    var before: Schedule?
    var after: Schedule
    var id: String { after.id }
}

extension CaptureMapper {
    /// "09:00" ← 540
    static func hhmm(_ minutes: Int) -> String {
        String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }

    /// 540 ← "09:00"
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    private static let weekdayCodes = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    /// What the chat's schedule actions do to my schedules. Unknown refs and
    /// unreadable hours are skipped; two actions on one schedule build on each other.
    static func scheduleChanges(
        _ wires: [ScheduleActionWire], context: ScheduleContext, now: Date, calendar: Calendar
    ) -> [ScheduleChange] {
        var changes: [ScheduleChange] = []
        for wire in wires {
            let week = wire.week.compactMap { day -> Schedule.DayHours? in
                guard let index = weekdayCodes.firstIndex(of: day.day),
                      let start = minutes(day.start), let end = minutes(day.end), start != end else { return nil }
                return Schedule.DayHours(weekday: index + 1, start: start, end: end)
            }
            let shifts = wire.shifts.compactMap { shift -> Schedule.Shift? in
                guard let date = Habits.date(fromKey: shift.date, calendar: calendar),
                      Habits.dayKey(date, calendar: calendar) == shift.date,
                      let start = minutes(shift.start), let end = minutes(shift.end), start != end else { return nil }
                return Schedule.Shift(day: shift.date, start: start, end: end)
            }
            let offDays = wire.offDays.filter { Habits.date(fromKey: $0, calendar: calendar) != nil }
            var rotation: Schedule.Rotation?
            if let r = wire.rotation, r.on > 0, let unit = Schedule.Rotation.Unit(rawValue: r.unit),
               Habits.date(fromKey: r.startDay, calendar: calendar) != nil,
               let start = minutes(r.start), let end = minutes(r.end) {
                rotation = Schedule.Rotation(on: r.on, off: max(r.off, 0), unit: unit, startDay: r.startDay, start: start, end: end)
            }
            let area: Item.Area = wire.area == "school" ? .school : .work
            let name = wire.name.trimmingCharacters(in: .whitespacesAndNewlines)

            var schedule: Schedule
            var before: Schedule?
            if wire.type == .create {
                let kind = Schedule.Kind(rawValue: wire.kind) ?? .weekly
                schedule = Schedule(
                    name: name.isEmpty ? (area == .school ? "School" : "Work") : name, area: area, kind: kind,
                    createdAt: now, updatedAt: now)
                switch kind {
                case .weekly: schedule.week = week
                case .rotation: schedule.rotation = rotation
                case .changing: break
                }
                guard !schedule.week.isEmpty || schedule.rotation != nil || !shifts.isEmpty else { continue }
            } else {
                guard let known = context.schedules[wire.scheduleRef] else { continue }
                if let index = changes.firstIndex(where: { $0.after.id == known.id }) {
                    before = changes[index].before
                    schedule = changes.remove(at: index).after
                } else {
                    before = known
                    schedule = known
                }
                if wire.type == .update {
                    if !name.isEmpty { schedule.name = name }
                    if !week.isEmpty {
                        schedule.week = week
                        schedule.kind = .weekly
                    }
                    if let rotation {
                        schedule.rotation = rotation
                        schedule.kind = .rotation
                    }
                }
            }
            // A dated shift wins over a day off on the same day, and replaces that day's hours.
            let shiftDays = Set(shifts.map(\.day))
            schedule.shifts.removeAll { shiftDays.contains($0.day) }
            schedule.shifts += shifts
            schedule.offDays.removeAll { shiftDays.contains($0) }
            for day in offDays where !shiftDays.contains(day) && !schedule.offDays.contains(day) {
                schedule.offDays.append(day)
                schedule.shifts.removeAll { $0.day == day }
            }
            guard schedule != before else { continue }
            schedule.updatedAt = now
            changes.append(ScheduleChange(before: before, after: schedule))
        }
        return changes
    }

    /// "Added Hospital: Tue, Wed, Sat 7 AM – 7 PM", "Updated Work", "3 shifts for Hospital".
    static func scheduleLine(_ change: ScheduleChange) -> String {
        guard let before = change.before else {
            return "Added \(change.after.name): \(Schedules.summary(change.after))"
        }
        let added = Set(change.after.shifts).subtracting(before.shifts).count
        let off = Set(change.after.offDays).subtracting(before.offDays).count
        var parts: [String] = []
        if added > 0 { parts.append(added == 1 ? "1 shift" : "\(added) shifts") }
        if off > 0 { parts.append(off == 1 ? "1 day off" : "\(off) days off") }
        if change.after.week != before.week || change.after.rotation != before.rotation || change.after.name != before.name {
            return "Updated \(change.after.name): \(Schedules.summary(change.after))"
        }
        return parts.isEmpty ? "Updated \(change.after.name)" : "\(change.after.name): \(parts.joined(separator: ", "))"
    }
}
