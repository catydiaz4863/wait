import Foundation

/// A photo of my schedule adds on (38.9): only the days in it change, and only from
/// today on. Past shifts are my history and stay exactly as they were, and so do days
/// after the photo. Pure, unit-tested.
enum SchedulePhoto {
    struct Row: Equatable, Identifiable {
        enum Status: Equatable { case new, changed }
        /// "2026-12-21"
        let day: String
        /// "7 AM – 3 PM", or "Off".
        let hours: String
        let status: Status
        /// What a changed day was: "7 AM – 3 PM", or "Off".
        let was: String?
        var id: String { day }
    }

    struct Review: Equatable {
        let rows: [Row]
        /// My schedule with the photo's days put in. Save this one.
        let merged: Schedule
    }

    /// What the chat read from the photo laid over my schedule. `read` is my schedule
    /// as the chat would leave it: the days that differ are the photo's.
    static func review(mine: Schedule, read: Schedule, today: String, calendar: Calendar) -> Review {
        let allDays = Set(mine.shifts.map(\.day)).union(mine.offDays).union(read.shifts.map(\.day)).union(read.offDays)
        let days = allDays.filter { day in
            day >= today && (Set(mine.shifts.filter { $0.day == day }) != Set(read.shifts.filter { $0.day == day })
                             || mine.offDays.contains(day) != read.offDays.contains(day))
        }.sorted()
        var merged = mine
        var rows: [Row] = []
        for day in days {
            guard let date = Habits.date(fromKey: day, calendar: calendar) else { continue }
            let before = Schedules.hours(mine, on: date, calendar: calendar)
            merged.shifts.removeAll { $0.day == day }
            merged.offDays.removeAll { $0 == day }
            let shifts = read.shifts.filter { $0.day == day }
            if shifts.isEmpty {
                // Off that day. Hours that change week to week are off unless there's a shift.
                if mine.kind != .changing { merged.offDays.append(day) }
            } else {
                merged.shifts += shifts
            }
            let after = Schedules.hours(merged, on: date, calendar: calendar)
            let same = before.map { "\($0.start)-\($0.end)" } == after.map { "\($0.start)-\($0.end)" }
            if same && !after.isEmpty { continue }  // the photo agrees with what I had
            rows.append(Row(
                day: day, hours: words(after), status: before.isEmpty || same ? .new : .changed,
                was: before.isEmpty || same ? nil : words(before)))
        }
        merged.shifts.sort { ($0.day, $0.start) < ($1.day, $1.start) }
        merged.offDays.sort()
        return Review(rows: rows, merged: merged)
    }

    private static func words(_ hours: [(start: Int, end: Int)]) -> String {
        hours.isEmpty ? "Off" : hours.map { Schedules.clock($0.start, $0.end) }.joined(separator: ", ")
    }

    /// What the chat is asked: just this schedule's shifts, nothing else.
    static func prompt(for schedule: Schedule) -> String {
        "This is a photo of my \(schedule.name) schedule (s1). Add every shift and day off it shows to s1 as dated shifts. "
            + "Don't change anything else and don't add anything else. "
            // W1: never guess a blurry 7 as a 9.
            + "Only add what you can read for sure. If the photo is too blurry, dark or cut off to read, add nothing "
            + "and say so in your question. If only some days or times are hard to read, add the ones you're sure of "
            + "and ask about the rest in your question, naming the days (\"I couldn't read Tuesday's start time\")."
    }
}
