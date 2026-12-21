import Foundation

/// The simple Add form from the + button (mocks 37.2–37.7): a name, Event / To-do /
/// 🎊 Occasion, when, where, who. Extras (repeat, remind me, note, must happen) stay
/// hidden until tapped. Pure: turns the form into an Item or an occasion. Unit-tested.
struct AddDraft: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case event, todo, occasion
        var id: String { rawValue }
        var label: String {
            switch self {
            case .event: return "📅 Event"
            case .todo: return "✅ To-do"
            case .occasion: return "🎊 Occasion"
            }
        }
    }

    /// The day chips: Today · Tomorrow · Sat 19 · Pick a day (to-dos: This week · Someday).
    enum DayPick: Hashable { case today, tomorrow, suggested, picked, thisWeek, someday }

    /// Events: Any time (no chip lit) · Morning · Afternoon · Evening · Set a time.
    /// To-dos: Any time · Set a time · Due by…
    /// To-dos: findTime = "✨ Find me a time" on that day (only picked when I ask, 49.3).
    enum TimePick: Hashable { case anyTime, part(PartOfDay), exact, dueBy, findTime }

    enum RepeatPick: String, CaseIterable, Identifiable {
        case daily, weekdays, weekly, monthly
        var id: String { rawValue }
        var label: String {
            switch self {
            case .daily: return "Every day"
            case .weekdays: return "Weekdays"
            case .weekly: return "Every week"
            case .monthly: return "Every month"
            }
        }
    }

    enum RemindPick: String, CaseIterable, Identifiable {
        case nightBefore, hourBefore, atTime
        var id: String { rawValue }
        var label: String {
            switch self {
            case .nightBefore: return "The night before"
            case .hourBefore: return "An hour before"
            case .atTime: return "When it starts"
            }
        }
        var choice: ReminderChoice {
            switch self {
            case .nightBefore: return ReminderChoice(nightBefore: true, minutesBefore: [])
            case .hourBefore: return ReminderChoice(nightBefore: false, minutesBefore: [60])
            case .atTime: return ReminderChoice(nightBefore: false, minutesBefore: [0])
            }
        }
    }

    var title = ""
    var kind: Kind = .event
    var dayPick: DayPick = .today
    /// The third chip: the day I opened it on (from the Calendar), else the coming Saturday.
    var suggestedDay: Date
    /// From "Pick a day".
    var pickedDay: Date
    var timePick: TimePick = .anyTime
    /// Only the time of day counts; the day comes from the chips.
    var start: Date
    var end: Date
    var place = ""
    var invite: Set<String> = []
    /// Picked a circle: a group, so it may be an occasion.
    var usedCircle = false
    /// Invite with a link, for people without wait. (needs an occasion).
    var link = false
    var everyoneSeesAddress = false
    var repeatPick: RepeatPick?
    var remindPick: RemindPick?
    /// Nil: the note field is hidden.
    var note: String?
    var must = false
    /// "No thanks" on "Make this an occasion?": not asked again for this one.
    var noOccasion = false
    /// Opened on a day or a time (from the Calendar): that day stays when it's a to-do.
    var openedOnDay = false
    /// I tapped a day chip myself.
    var dayChosen = false

    /// New, from Home (now) or from the Calendar (the day I'm looking at, or a time I tapped).
    init(now: Date, calendar: Calendar, on day: Date? = nil, at time: Date? = nil, minutes: Int? = nil) {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let firstTime = WhenSelection.firstTime(on: time ?? day ?? now, now: now, calendar: calendar)
        start = time ?? firstTime
        end = start.addingTimeInterval(TimeInterval((minutes ?? 60) * 60))
        if time != nil { timePick = .exact }
        openedOnDay = time != nil || day != nil
        let opened = (time ?? day).map { calendar.startOfDay(for: $0) }
        pickedDay = opened ?? today
        if let opened, opened != today, opened != tomorrow {
            suggestedDay = opened
            dayPick = .suggested
        } else {
            suggestedDay = Self.comingSaturday(after: tomorrow, calendar: calendar)
            dayPick = opened == tomorrow ? .tomorrow : .today
        }
    }

    /// Switched to ✅ To-do: no date unless I picked one or opened it on a day (49.3).
    mutating func becameTodo() {
        guard !openedOnDay, !dayChosen else { return }
        dayPick = .someday
        timePick = .anyTime
    }

    /// The first Saturday after this day.
    static func comingSaturday(after day: Date, calendar: Calendar) -> Date {
        var next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        while calendar.component(.weekday, from: next) != 7 {
            next = calendar.date(byAdding: .day, value: 1, to: next) ?? next
        }
        return calendar.startOfDay(for: next)
    }

    /// The picked day (start of day). Nil for This week and Someday.
    func day(now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch dayPick {
        case .today: return today
        case .tomorrow: return calendar.date(byAdding: .day, value: 1, to: today)
        case .suggested: return calendar.startOfDay(for: suggestedDay)
        case .picked: return calendar.startOfDay(for: pickedDay)
        case .thisWeek, .someday: return nil
        }
    }

    /// That day at the time of `clock`.
    static func on(_ day: Date, at clock: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: clock)
        return calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    /// The set start and end on the picked day. An end before the start runs past midnight.
    func times(on day: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let from = Self.on(day, at: start, calendar: calendar)
        var to = Self.on(day, at: end, calendar: calendar)
        if to <= from { to = calendar.date(byAdding: .day, value: 1, to: to) ?? to }
        return (from, to)
    }

    var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanPlace: String { place.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Friends can be invited to a dated event that doesn't repeat.
    var canInvite: Bool { kind == .event && repeatPick == nil }

    // MARK: - The item

    func item(now: Date, calendar: Calendar) -> Item {
        var item = Item(title: cleanTitle)
        item.kind = kind == .todo ? .task : .plan
        item.importance = must ? .must : .nice
        let today = calendar.startOfDay(for: now)

        switch (kind, dayPick) {
        case (.todo, .someday):
            item.timePrecision = .none
        case (.todo, .thisWeek):
            let sunday = Self.endOfWeek(from: today, calendar: calendar)
            item.startAt = today
            item.timePrecision = sunday == today ? .day : .range
            item.endAt = sunday == today ? nil : sunday
        default:
            let day = self.day(now: now, calendar: calendar) ?? today
            item.startAt = day
            switch timePick {
            case .anyTime, .findTime:
                item.timePrecision = .day
            case .part(let part):
                item.timePrecision = .partOfDay
                item.partOfDay = part
            case .exact:
                let span = times(on: day, calendar: calendar)
                item.timePrecision = .exact
                item.startAt = span.start
                if kind != .todo { item.endAt = span.end }
            case .dueBy:
                item.timePrecision = .none
                item.startAt = nil
                item.dueAt = Self.on(day, at: start, calendar: calendar)
            }
        }

        if !cleanPlace.isEmpty { item.location = cleanPlace }
        if let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty { item.note = note }
        if let repeatPick {
            if item.startAt == nil {
                item.timePrecision = .day
                item.startAt = today
                item.dueAt = nil
            }
            item.repeatRule = Self.rule(repeatPick)
        }
        if let remindPick, item.startAt != nil { item.reminders = remindPick.choice }
        return item
    }

    static func rule(_ pick: RepeatPick) -> RepeatRule {
        switch pick {
        case .daily: return RepeatRule(unit: .day)
        case .weekdays: return RepeatRule(unit: .week, weekdays: [2, 3, 4, 5, 6])
        case .weekly: return RepeatRule(unit: .week)
        case .monthly: return RepeatRule(unit: .month)
        }
    }

    /// The Sunday that ends this week (today if it's Sunday).
    static func endOfWeek(from day: Date, calendar: Calendar) -> Date {
        var next = calendar.startOfDay(for: day)
        while calendar.component(.weekday, from: next) != 1 {
            next = calendar.date(byAdding: .day, value: 1, to: next) ?? next
        }
        return next
    }

    // MARK: - "Make this an occasion?" (37.5)

    /// Names that sound like a big deal.
    static let bigWords = [
        "birthday", "bday", "party", "posada", "trip", "wedding", "shower", "reunion", "graduation", "quinceañera",
        "quince", "bbq", "cookout", "potluck", "housewarming", "game night", "festival", "concert", "christmas",
        "thanksgiving", "friendsgiving", "new year", "baby shower", "bachelorette", "camping",
    ]

    /// The first big word in the name, as typed in the list ("posada"). Nil if none.
    static func bigWord(in title: String) -> String? {
        let text = " " + title.lowercased().filter { $0.isLetter || $0 == " " || $0 == "ñ" } + " "
        return bigWords.filter { text.contains(" \($0) ") || text.contains(" \($0)s ") }
            .max { $0.count < $1.count }
    }

    /// Why it might be an occasion, said on the card. Nil: don't ask.
    var occasionWhy: String? {
        guard kind == .event, !noOccasion else { return nil }
        if link { return "A link lets anyone answer, even without wait. Links come with occasions." }
        let many = invite.count >= 3 || (usedCircle && invite.count >= 2)
        let word = Self.bigWord(in: title)
        let pitch = "Get the fun page, a link for anyone, and who’s going."
        switch (many, word) {
        case (true, let word?): return "\(invite.count) people and \(Self.article(word)) \(word)! \(pitch)"
        case (true, nil): return "\(invite.count) people! \(pitch)"
        case (false, let word?): return "\(Self.article(word).capitalized) \(word)! \(pitch)"
        case (false, nil): return nil
        }
    }

    static func article(_ word: String) -> String {
        guard let first = word.first else { return "a" }
        return "aeiou".contains(first) ? "an" : "a"
    }

    // MARK: - As an occasion

    /// "Posada 🎄" → ("Posada", "🎄"). No emoji at the end: a guess from the name.
    static func splitEmoji(_ title: String) -> (title: String, emoji: String) {
        var text = title.trimmingCharacters(in: .whitespaces)
        var emoji = ""
        while let last = text.last, last.isEmojiLike {
            emoji = String(last) + emoji
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        if emoji.isEmpty { emoji = guessEmoji(text) }
        return (text, emoji)
    }

    static func guessEmoji(_ title: String) -> String {
        let pairs: [(String, String)] = [
            ("posada", "🎄"), ("christmas", "🎄"), ("birthday", "🎂"), ("bday", "🎂"), ("wedding", "💍"),
            ("shower", "🎁"), ("trip", "🧳"), ("camping", "🏕️"), ("bbq", "🍖"), ("cookout", "🍖"), ("concert", "🎶"),
            ("thanksgiving", "🦃"), ("friendsgiving", "🦃"), ("game night", "🎲"), ("new year", "🥂"), ("graduation", "🎓"),
        ]
        let lower = title.lowercased()
        return pairs.first { lower.contains($0.0) }?.1 ?? "🎉"
    }

    /// The same thing as an occasion with the day set (37.6), ready for "who's invited".
    func occasion(now: Date, calendar: Calendar) -> SharedPlanDraft {
        var draft = SharedPlanDraft.starter
        let split = Self.splitEmoji(cleanTitle)
        draft.title = split.title
        draft.emoji = split.emoji
        draft.dayIsSet = true
        let day = self.day(now: now, calendar: calendar) ?? calendar.startOfDay(for: now)
        draft.day = day
        draft.time = timePick == .exact ? times(on: day, calendar: calendar).start : nil
        draft.place = cleanPlace
        draft.invite = invite
        draft.link = link
        draft.everyoneSeesAddress = everyoneSeesAddress
        return draft
    }

    // MARK: - Words

    /// "Sat, Dec 19 · 7 – 9 PM", for the When row.
    func whenText(now: Date, calendar: Calendar) -> String {
        if kind == .todo && dayPick == .someday { return "No date" }
        if kind == .todo && dayPick == .thisWeek { return "This week" }
        guard let day = day(now: now, calendar: calendar) else { return "" }
        let dayText = calendar.isDate(day, inSameDayAs: now) ? "Today"
            : calendar.isDate(day, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now) ?? now) ? "Tomorrow"
            : Self.dayLabel(day, calendar: calendar)
        switch timePick {
        case .anyTime: return dayText
        case .findTime: return "\(dayText) · ✨ a free time"
        case .part(let part): return "\(dayText) · \(part.label)"
        case .dueBy:
            let shown = dayText == "Today" || dayText == "Tomorrow" ? dayText.lowercased() : dayText
            return "Due \(shown) by \(Self.timeLabel(start, calendar: calendar))"
        case .exact:
            let span = times(on: day, calendar: calendar)
            if kind == .todo { return "\(dayText) · \(Self.timeLabel(span.start, calendar: calendar))" }
            return "\(dayText) · \(Self.spanLabel(span.start, span.end, calendar: calendar))"
        }
    }

    /// "Sat, Dec 19".
    static func dayLabel(_ day: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: day)
    }

    /// "Sat 19", for the chip.
    static func chipLabel(_ day: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE d"
        return formatter.string(from: day)
    }

    /// "7 PM", "7:30 PM".
    static func timeLabel(_ time: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        let shown = hour % 12 == 0 ? 12 : hour % 12
        let half = hour < 12 ? "AM" : "PM"
        return minute == 0 ? "\(shown) \(half)" : String(format: "%d:%02d %@", shown, minute, half)
    }

    /// "7 – 9 PM", "11 AM – 1 PM".
    static func spanLabel(_ from: Date, _ to: Date, calendar: Calendar) -> String {
        let start = timeLabel(from, calendar: calendar), end = timeLabel(to, calendar: calendar)
        let sameHalf = (calendar.component(.hour, from: from) < 12) == (calendar.component(.hour, from: to) < 12)
        if sameHalf, let space = start.lastIndex(of: " ") { return "\(start[..<space]) – \(end)" }
        return "\(start) – \(end)"
    }
}

private extension Character {
    /// 🎄, 🎂, ❤️: an emoji picture (not a digit or #).
    var isEmojiLike: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        return scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value > 0x238C)
    }
}
