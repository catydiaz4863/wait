import Foundation

/// 📸 Diary lists (65): outfit of the day, a journal, notes. No checking: each thing has
/// a day, newest first, grouped by month. An optional daily reminder (DiaryReminder)
/// lives on this phone only.
enum Diary {
    /// Its day: the one picked, else the day it was added.
    static func day(_ entry: ListEntry, calendar: Calendar) -> String {
        if let day = entry.day, Habits.date(fromKey: day, calendar: calendar) != nil { return day }
        return Habits.dayKey(entry.createdAt, calendar: calendar)
    }

    /// Midnight of its day.
    static func date(_ entry: ListEntry, calendar: Calendar) -> Date {
        Habits.date(fromKey: day(entry, calendar: calendar), calendar: calendar) ?? entry.createdAt
    }

    /// Newest day first; on the same day, the newest added first.
    static func sorted(_ entries: [ListEntry], calendar: Calendar) -> [ListEntry] {
        entries.filter { $0.deletedAt == nil }.sorted {
            let a = day($0, calendar: calendar), b = day($1, calendar: calendar)
            return a == b ? $0.createdAt > $1.createdAt : a > b
        }
    }

    struct Month: Identifiable, Equatable {
        /// "DECEMBER", or "DECEMBER 2025" for another year.
        let title: String
        let entries: [ListEntry]
        var id: String { title }
    }

    /// Newest month first, each newest first.
    static func months(_ entries: [ListEntry], now: Date, calendar: Calendar) -> [Month] {
        var result: [Month] = []
        for entry in sorted(entries, calendar: calendar) {
            let title = monthTitle(date(entry, calendar: calendar), now: now, calendar: calendar)
            if let last = result.last, last.title == title {
                result[result.count - 1] = Month(title: title, entries: last.entries + [entry])
            } else {
                result.append(Month(title: title, entries: [entry]))
            }
        }
        return result
    }

    static func monthTitle(_ date: Date, now: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle().month(.wide)
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date.formatted(style).uppercased()
    }

    /// Days with something on them, as "2026-12-24".
    static func days(_ entries: [ListEntry], calendar: Calendar) -> Set<String> {
        Set(entries.filter { $0.deletedAt == nil }.map { day($0, calendar: calendar) })
    }

    /// 🔥 Days in a row up to today. A day not done yet doesn't break it: it counts back
    /// from yesterday until today has one.
    static func streak(_ entries: [ListEntry], now: Date, calendar: Calendar) -> Int {
        let done = days(entries, calendar: calendar)
        var day = calendar.startOfDay(for: now)
        if !done.contains(Habits.dayKey(day, calendar: calendar)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while done.contains(Habits.dayKey(day, calendar: calendar)) {
            count += 1
            guard let before = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = before
        }
        return count
    }

    /// "Thu 24" on a grid picture.
    static func badge(_ entry: ListEntry, calendar: Calendar) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date(entry, calendar: calendar).formatted(style)
    }

    /// "Thu, Dec 24", the page's title.
    static func longDay(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date.formatted(style)
    }
}

/// ⏰ A diary's daily reminder (65.6). Mine alone, on this phone: everyone on a shared
/// diary picks their own. Off until turned on (a diary template can turn it on).
struct DiaryReminder: Codable, Equatable {
    var on = false
    /// Minutes from midnight: 8:00 AM.
    var minutes = 8 * 60
    /// Weekdays, 1 = Sunday … 7 = Saturday. Nil: every day.
    var days: [Int]?
    /// 📅 A small block on my calendar each of those days. It's never busy for friends.
    var calendar = true
    /// 🔥 Days in a row, on the list. It never nags.
    var streak = true
    /// The title's emoji: "👕 Outfit of the day".
    var emoji = "📸"

    static let weekdays = [2, 3, 4, 5, 6]

    func includes(weekday: Int) -> Bool { days.map { $0.isEmpty || $0.contains(weekday) } ?? true }

    /// "Every day at 8:00 AM", "Weekdays at 7:30 AM".
    func summary(calendar cal: Calendar) -> String {
        let which: String
        switch days {
        case nil: which = "Every day"
        case let picked? where picked.isEmpty || Set(picked).count == 7: which = "Every day"
        case let picked? where Set(picked) == Set(Self.weekdays): which = "Weekdays"
        case let picked?:
            let names = cal.shortWeekdaySymbols
            which = picked.sorted().compactMap { $0 >= 1 && $0 <= 7 ? names[$0 - 1] : nil }.joined(separator: ", ")
        }
        return "\(which) at \(Self.time(minutes))"
    }

    static func time(_ minutes: Int) -> String {
        var parts = DateComponents()
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        let date = Calendar.current.date(from: parts) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    // MARK: Saved on this phone

    private static func key(_ listId: String) -> String { "diaryReminder.\(listId)" }

    static func get(_ listId: String, defaults: UserDefaults = .standard) -> DiaryReminder {
        guard let data = defaults.data(forKey: key(listId)),
              let saved = try? JSONDecoder().decode(DiaryReminder.self, from: data) else { return DiaryReminder() }
        return saved
    }

    static func set(_ reminder: DiaryReminder, for listId: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(reminder) { defaults.set(data, forKey: key(listId)) }
    }

    /// A deleted list's reminder goes with it.
    static func forget(_ listId: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(listId))
    }
}

/// When the reminders fire and where the calendar blocks go (65.6–65.8).
enum DiaryReminders {
    static let idPrefix = "wait.diary."

    struct Planned: Equatable {
        let id: String
        let listId: String
        let title: String
        let body: String
        let fireDate: Date
    }

    /// The next week of reminders: each picked day at its time, from now on, skipping a
    /// day that already has something (no nagging once it's done).
    static func planned(lists: [ItemList], entries: [ListEntry], now: Date, calendar: Calendar,
                        reminder: (String) -> DiaryReminder, days ahead: Int = 7) -> [Planned] {
        var result: [Planned] = []
        for list in lists where list.deletedAt == nil && list.isDiary {
            let settings = reminder(list.id)
            guard settings.on else { continue }
            let done = Diary.days(entries.filter { $0.listId == list.id }, calendar: calendar)
            let start = calendar.startOfDay(for: now)
            for offset in 0..<ahead {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                      settings.includes(weekday: calendar.component(.weekday, from: day)),
                      let fire = calendar.date(byAdding: .minute, value: settings.minutes, to: day),
                      fire > now else { continue }
                let key = Habits.dayKey(day, calendar: calendar)
                guard !done.contains(key) else { continue }
                result.append(Planned(
                    id: "\(idPrefix)\(list.id).\(key)", listId: list.id,
                    title: "\(settings.emoji) \(list.name)",
                    body: list.features.photos ? "Tap to take today’s picture" : "Tap to write today’s",
                    fireDate: fire))
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }

    struct Block: Equatable {
        let listId: String
        let title: String
        let start: Date
        /// Something's already on the list for that day: it shows ✓ and fades.
        let done: Bool
    }

    /// The small calendar blocks (65.7), on days between from and to.
    static func blocks(lists: [ItemList], entries: [ListEntry], from: Date, to: Date, calendar: Calendar,
                       reminder: (String) -> DiaryReminder) -> [Block] {
        var result: [Block] = []
        for list in lists where list.deletedAt == nil && list.isDiary {
            let settings = reminder(list.id)
            guard settings.on, settings.calendar else { continue }
            let done = Diary.days(entries.filter { $0.listId == list.id }, calendar: calendar)
            var day = calendar.startOfDay(for: from)
            while day < to {
                if settings.includes(weekday: calendar.component(.weekday, from: day)),
                   let start = calendar.date(byAdding: .minute, value: settings.minutes, to: day),
                   start >= from, start < to {
                    result.append(Block(listId: list.id, title: "\(settings.emoji) \(list.name)", start: start,
                                        done: done.contains(Habits.dayKey(day, calendar: calendar))))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return result.sorted { $0.start < $1.start }
    }
}
