import Foundation

/// Settings → How you plan & your day: what each answer changes, in plain words.
/// Pure, unit-tested. Keep these in step with what the answers really do
/// (Reminders, CalendarView.defaultMode, HomeView.topCard, ResurfaceRules, Setup).
enum PlanSummary {
    /// What this way of planning changes.
    static func changes(_ planning: SetupAnswers.Planning) -> [String] {
        switch planning {
        case .byTheHour:
            return ["Home shows your whole day, hour by hour",
                    "Reminders the night before and before each plan",
                    "Calendar opens on 3 days, work hours shown",
                    "Unfinished things come back quickly"]
        case .inBetween:
            return ["Home leads with Up next and folds the rest",
                    "Reminders for plans and important to-dos",
                    "Calendar opens on Week, work hours faint",
                    "Unfinished things come back every week or two"]
        case .messy:
            return ["Home leads with Up next, folded short",
                    "Reminders only for important or set-time plans",
                    "Calendar opens on Month, work hours hidden",
                    "Unfinished things come back slowly"]
        }
    }

    /// "Rundown 6:30 AM · check-in 7:30 PM · quiet 9 PM – 6 AM · suggests times 6 AM – 9 PM"
    static func dayLine(_ day: SetupAnswers.Day) -> String {
        var answers = SetupAnswers()
        answers.day = day
        let rules = answers.notificationRules
        func clock(_ hour: Int, _ minute: Int) -> String { Rhythm.clock(hour * 60 + minute) }
        let times = day.hours.map { "suggests times \(Rhythm.label($0))" } ?? "suggests times around your usual hours"
        return ["Rundown \(clock(rules.briefHour, rules.briefMinute))",
                "check-in \(clock(rules.sweepHour, rules.sweepMinute))",
                "quiet \(clock(rules.quietStartHour, rules.quietStartMinute)) – \(clock(rules.quietEndHour, rules.quietEndMinute))",
                times].joined(separator: " · ")
    }

    /// The few lines up top: "🌅 Day starts 6:30 AM · 🤫 quiet from 9 PM", …
    static func lines(_ answers: SetupAnswers, ideas: Ideas.ShowMode, schedules: Int) -> [String] {
        let rules = answers.notificationRules
        let reminders: String
        switch answers.planning {
        case .byTheHour: reminders = "🔔 More reminders"
        case .inBetween: reminders = "🔔 Some reminders"
        case .messy: reminders = "🔕 Few reminders"
        }
        let calendar: String
        switch answers.planning {
        case .byTheHour: calendar = "3 days"
        case .inBetween: calendar = "Week"
        case .messy: calendar = "Month"
        }
        var third: [String] = []
        if answers.areasOn {
            third.append(schedules > 0 ? "🏷 Work & school apart · \(schedules) schedule\(schedules == 1 ? "" : "s")"
                                       : "🏷 Work & school apart")
        }
        switch ideas {
        case .everyDay: third.append("✨ Ideas every day")
        case .freeDays: third.append("✨ Ideas on free days")
        case .off: third.append("✨ Ideas off")
        }
        return [
            "🌅 Day starts \(Rhythm.clock(rules.briefHour * 60 + rules.briefMinute)) · 🤫 quiet from \(Rhythm.clock(rules.quietStartHour * 60 + rules.quietStartMinute))",
            "\(reminders) · 📅 Calendar opens on \(calendar)",
            third.joined(separator: " · "),
        ]
    }

    /// "🎓 Class schedule", "💼 Work schedule"
    static func scheduleLabel(_ area: Item.Area) -> String {
        area == .school ? "🎓 Class schedule" : "💼 Work schedule"
    }
}
