import Foundation

/// Work and school days on Home and in notifications (38.3 – 38.5): today's card, the
/// night-before heads-up, the wake-up offer for early ones, and asking for my next
/// schedule. Pure logic, unit-tested; the settings and what I said live in UserDefaults.
enum WorkDay {
    /// "Early" means it starts before 7 AM.
    static let earlyBefore = 7 * 60

    // MARK: - Settings (My schedule → Reminders)

    static let nightBeforeKey = "scheduleNightBefore"
    static let earlyWakeKey = "scheduleEarlyWake"
    static let askNextKey = "scheduleAskNext"

    static func isOn(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    // MARK: - Today (38.3)

    struct Today: Equatable {
        let block: Schedules.Block
        /// 0…1 once it's started.
        let progress: Double
        /// "3 hours left", "Starts in 2 hours", "Starts at 7 AM".
        let line: String
    }

    /// The stretch to show on Home today: the one going on, else the next one today.
    /// Nil after the last one ends (the card goes away).
    static func today(_ schedules: [Schedule], now: Date, calendar: Calendar) -> Today? {
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let blocks = Schedules.blocks(schedules, from: start, to: end, calendar: calendar).filter { $0.end > now }
        guard let block = blocks.first(where: { $0.start <= now }) ?? blocks.first(where: { $0.start >= start && $0.start < end })
        else { return nil }
        let length = block.end.timeIntervalSince(block.start)
        if block.start <= now {
            let remaining = block.end.timeIntervalSince(now)
            return Today(block: block, progress: length > 0 ? min(max(1 - remaining / length, 0), 1) : 0,
                         line: "\(left(remaining)) left")
        }
        let until = block.start.timeIntervalSince(now)
        let line = until <= 3 * 3600 ? "Starts in \(left(until))" : "Starts at \(clock(block.start, calendar: calendar))"
        return Today(block: block, progress: 0, line: line)
    }

    /// Nothing today, but I do work or go to school: "🌴 Day off" in small print.
    static func isDayOff(_ schedules: [Schedule], now: Date, calendar: Calendar) -> Bool {
        guard schedules.contains(where: { $0.deletedAt == nil }) else { return false }
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
        return Schedules.blocks(schedules, from: start, to: end, calendar: calendar).isEmpty
    }

    /// "3 hours", "45 min", "1 hour".
    static func left(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "\(max(minutes, 1)) min" }
        let hours = Int((Double(minutes) / 60).rounded())
        return hours == 1 ? "1 hour" : "\(hours) hours"
    }

    static func clock(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Rhythm.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    // MARK: - Early ones and wake-ups (38.3, 38.4)

    /// A shift's wake-up and notifications are about this id: "shift-<schedule>-<day>".
    static let shiftPrefix = "shift-"

    static func shiftId(_ block: Schedules.Block, calendar: Calendar) -> String {
        "\(shiftPrefix)\(block.scheduleId)-\(Habits.dayKey(block.start, calendar: calendar))"
    }

    static func isEarly(_ block: Schedules.Block, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: block.start)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return minute >= 3 * 60 && minute < earlyBefore
    }

    /// The next early one in the coming day and a half without a wake-up, that I didn't
    /// say No thanks to: Home offers a wake-up for it.
    static func nextEarly(_ schedules: [Schedule], now: Date, wakes: Set<String>, declined: Set<String>,
                          calendar: Calendar) -> Schedules.Block? {
        Schedules.blocks(schedules, from: now, to: now.addingTimeInterval(36 * 3600), calendar: calendar)
            .first { block in
                let id = shiftId(block, calendar: calendar)
                return block.start > now && isEarly(block, calendar: calendar)
                    && !wakes.contains(id) && !declined.contains(id)
            }
    }

    /// A stand-in plan for a shift, so a wake-up can be set for it. Never saved.
    static func standIn(_ block: Schedules.Block, calendar: Calendar) -> Item {
        var item = Item(title: block.name)
        item.id = shiftId(block, calendar: calendar)
        item.kind = .plan
        item.firmness = .locked
        item.timePrecision = .exact
        item.startAt = block.start
        item.endAt = block.end
        return item
    }

    /// The stand-in for a shift id, if that shift is still on.
    static func standIn(id: String, schedules: [Schedule], now: Date, calendar: Calendar) -> Item? {
        Schedules.blocks(schedules, from: now.addingTimeInterval(-6 * 3600), to: now.addingTimeInterval(8 * 86400),
                         calendar: calendar)
            .first { shiftId($0, calendar: calendar) == id }
            .map { standIn($0, calendar: calendar) }
    }

    // MARK: - The night before (38.4)

    /// "💼 Work tomorrow · 9 AM – 5 PM" the evening before each work or school day, at my
    /// check-in time. An early one asks about a wake-up instead (unless one is set).
    static func nightBefore(
        _ schedules: [Schedule], today: Date, days: Int, sweepHour: Int, sweepMinute: Int,
        wakes: Set<String>, nightBefore: Bool, earlyWake: Bool, calendar: Calendar
    ) -> [PlannedNotification] {
        guard nightBefore || earlyWake else { return [] }
        var out: [PlannedNotification] = []
        for offset in 1...max(days, 1) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day),
                  let eve = calendar.date(byAdding: .day, value: -1, to: day),
                  let fireAt = calendar.date(bySettingHour: sweepHour, minute: sweepMinute, second: 0, of: eve)
            else { continue }
            // The first stretch starting that day, per schedule.
            var seen = Set<String>()
            for block in Schedules.blocks(schedules, from: day, to: next, calendar: calendar) where block.start >= day {
                guard seen.insert(block.scheduleId).inserted else { continue }
                let id = shiftId(block, calendar: calendar)
                let hours = "\(clock(block.start, calendar: calendar)) – \(clock(block.end, calendar: calendar))"
                let school = block.area == .school
                if earlyWake && isEarly(block, calendar: calendar) && !wakes.contains(id) {
                    out.append(PlannedNotification(
                        id: "\(NotificationPlanner.idPrefix)shift.\(id)",
                        kind: .shift, fireDate: fireAt,
                        title: "⏰ Early \(school ? "class" : "shift") tomorrow · \(clock(block.start, calendar: calendar))",
                        body: "Want a wake-up? wait. can ring until you’re up.",
                        itemID: id, category: .wakeOffer))
                } else if nightBefore {
                    out.append(PlannedNotification(
                        id: "\(NotificationPlanner.idPrefix)shift.\(id)",
                        kind: .shift, fireDate: fireAt,
                        title: "\(school ? "🎓 School" : "💼 Work") tomorrow · \(hours)",
                        body: "\(block.name). Anything to get ready tonight?",
                        itemID: nil))
                }
            }
        }
        return out
    }

    // MARK: - Asking for my next schedule (38.5)

    /// The day I usually add my next shifts (1 = Sunday), once I've done it on the same
    /// weekday at least twice, out of the last few times.
    static func usualAddDay(_ weekdays: [Int]) -> Int? {
        let recent = weekdays.suffix(6)
        let counts = Dictionary(grouping: recent, by: { $0 }).mapValues(\.count)
        guard let best = counts.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }), best.value >= 2 else { return nil }
        return best.key
    }

    /// The last day a changing schedule has shifts for.
    static func lastShiftDay(_ schedule: Schedule) -> String? {
        schedule.shifts.map(\.day).max()
    }

    /// When to ask "📸 Got next week's schedule?": only for hours that change week to
    /// week, while my shifts run out within a week. On the day I usually add them, else
    /// 2 days before my last shift; "Not yet" asks once more the next day, then waits.
    static func askAt(_ schedule: Schedule, addDays: [Int], notYetOn: String?, now: Date, askHour: Int,
                      calendar: Calendar) -> Date? {
        guard schedule.deletedAt == nil, schedule.kind == .changing,
              let lastKey = lastShiftDay(schedule), let last = Habits.date(fromKey: lastKey, calendar: calendar)
        else { return nil }
        let today = calendar.startOfDay(for: now)
        let runsOutIn = calendar.dateComponents([.day], from: today, to: last).day ?? 0
        guard runsOutIn >= -1, runsOutIn <= 6 else { return nil }
        func at(_ day: Date) -> Date? {
            calendar.date(bySettingHour: askHour, minute: 0, second: 0, of: day).flatMap { $0 > now ? $0 : nil }
        }
        if notYetOn == "done" { return nil }  // said Not yet twice: it waits for new shifts
        if let notYetOn, let said = Habits.date(fromKey: notYetOn, calendar: calendar) {
            // Said "Not yet": once more the next day, then it waits until shifts are added.
            guard let next = calendar.date(byAdding: .day, value: 1, to: said) else { return nil }
            return at(next)
        }
        var candidates: [Date] = []
        if let usual = usualAddDay(addDays) {
            for offset in 0..<7 {
                if let day = calendar.date(byAdding: .day, value: offset, to: today),
                   calendar.component(.weekday, from: day) == usual, day <= last, let when = at(day) {
                    candidates.append(when)
                    break
                }
            }
        }
        if let fallback = calendar.date(byAdding: .day, value: -2, to: last), let when = at(max(fallback, today)) {
            candidates.append(when)
        }
        return candidates.min()
    }

    /// "You usually get it on Sundays. Snap it and wait. fills in your shifts."
    static func askBody(addDays: [Int]) -> String {
        guard let usual = usualAddDay(addDays) else { return "Snap it and wait. fills in your shifts." }
        let name = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][usual - 1]
        return "You usually get it on \(name)s. Snap it and wait. fills in your shifts."
    }

    /// "📸 Your shifts end Saturday" on Home: within 2 days of my last shift.
    static func endsSoon(_ schedule: Schedule, now: Date, calendar: Calendar) -> Date? {
        guard schedule.deletedAt == nil, schedule.kind == .changing,
              let lastKey = lastShiftDay(schedule), let last = Habits.date(fromKey: lastKey, calendar: calendar)
        else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: last).day ?? 0
        return (0...2).contains(days) ? last : nil
    }

    /// Shifts added past the last day I had: the weekday I added them on counts toward
    /// "you usually get it on …".
    static func addedNewWeek(before: Schedule?, after: Schedule) -> Bool {
        guard after.kind == .changing, let newLast = lastShiftDay(after) else { return false }
        guard let before, let oldLast = lastShiftDay(before) else { return true }
        return newLast > oldLast
    }
}

/// The My schedule reminder switches and what I said, handed to the notification planner.
struct WorkReminders: Equatable {
    /// The next-schedule ask: in the late afternoon, before the evening check-in.
    static let askHour = 17
    /// The ask's notification is about "schedask-<schedule id>".
    static let askPrefix = "schedask-"

    var nightBefore = true
    var earlyWake = true
    var askNext = true
    /// Per schedule: weekdays I added new shifts on.
    var addDays: [String: [Int]] = [:]
    /// Per schedule: the day I said "Not yet" ("done" after the second).
    var notYet: [String: String] = [:]
}
