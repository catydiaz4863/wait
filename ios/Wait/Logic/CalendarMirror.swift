import Foundation

/// The phone's own calendars (Apple Calendar, plus Google or Outlook added to the iPhone),
/// shown in wait. read only. Nothing here is saved or sent to wait.'s servers: events are
/// read from the phone each time and turned into stand-in plans that are never saved.
/// Pure logic, unit-tested; reading the phone is in Store/CalendarService.swift.
enum CalendarMirror {
    /// Stand-in ids start with this, so everything can tell they're not mine to change.
    static let prefix = "calendar:"

    /// One event (one occurrence of a repeating one), as read from the phone.
    struct Event: Equatable, Identifiable {
        /// Unique per occurrence: calendar, event and start.
        var id: String
        var calendarId: String
        var title: String
        var start: Date
        var end: Date
        var isAllDay = false
        var location: String?
        /// It has an alert of its own, so wait. doesn't add another.
        var hasAlarm = false
        /// Marked "free" in the calendar: shown, not busy.
        var isFree = false
        /// An invite I said no to.
        var declined = false
    }

    /// One of the phone's calendars.
    struct Info: Equatable, Identifiable {
        enum Kind: Equatable { case normal, holidays, birthdays }
        var id: String
        var title: String
        /// "iCloud", "Gmail", "Subscribed".
        var source: String
        /// 0xRRGGBB, the color it has in the Calendar app.
        var color: UInt32
        var kind: Kind = .normal
    }

    /// My choices in Settings → Calendars. Kept on this phone.
    struct Prefs: Codable, Equatable {
        /// "Show my calendar in wait."
        var on = false
        /// Calendars I switched off. Holidays and birthdays start off (see `isShown`).
        var off: Set<String> = []
        /// Holidays and birthdays I switched on.
        var turnedOn: Set<String> = []
        var countsBusy = true
        /// wait. reminders for events that have no alert of their own.
        var remindsToo = true
        var chatSees = true
        /// "Used as": calendar id → the schedule its events are the hours of.
        var usedAs: [String: String] = [:]
        /// Calendars wait. already asked about ("Are these your Starbucks shifts?").
        var asked: Set<String> = []
    }

    static func isEvent(_ item: Item) -> Bool { item.id.hasPrefix(prefix) }

    /// The calendar a stand-in came from.
    static func calendarId(of item: Item) -> String? {
        guard isEvent(item) else { return nil }
        return item.id.dropFirst(prefix.count).split(separator: "|", maxSplits: 1).first.map(String.init)
    }

    static func isShown(_ calendar: Info, prefs: Prefs) -> Bool {
        if calendar.kind == .normal { return !prefs.off.contains(calendar.id) }
        return prefs.turnedOn.contains(calendar.id)
    }

    // MARK: - Stand-ins

    /// Events as plans for Home and the calendar: only shown calendars, never declined
    /// invites, and never one I already have in wait. (same name, same time).
    /// Events from a calendar used as a schedule count as that schedule's work or school.
    static func items(
        _ events: [Event], calendars: [Info], prefs: Prefs, schedules: [Schedule], mine: [Item], calendar: Calendar
    ) -> [Item] {
        shown(events, calendars: calendars, prefs: prefs, mine: mine, calendar: calendar).map { event in
            item(for: event, area: area(of: event.calendarId, prefs: prefs, schedules: schedules), calendar: calendar)
        }
    }

    /// What picking free times and Ideas go around: timed events that aren't marked free.
    /// All-day ones (vacation, holidays) never count as busy.
    static func busyItems(
        _ events: [Event], calendars: [Info], prefs: Prefs, schedules: [Schedule], mine: [Item], calendar: Calendar
    ) -> [Item] {
        guard prefs.countsBusy else { return [] }
        return shown(events, calendars: calendars, prefs: prefs, mine: mine, calendar: calendar)
            .filter { !$0.isAllDay && !$0.isFree }
            .map { item(for: $0, area: area(of: $0.calendarId, prefs: prefs, schedules: schedules), calendar: calendar) }
    }

    static func shown(_ events: [Event], calendars: [Info], prefs: Prefs, mine: [Item], calendar: Calendar) -> [Event] {
        guard prefs.on else { return [] }
        let visible = Set(calendars.filter { isShown($0, prefs: prefs) }.map(\.id))
        let waitOnes = mine.filter { !isEvent($0) && $0.deletedAt == nil && $0.status != .dropped }
        return events.filter { event in
            visible.contains(event.calendarId) && !event.declined
                && !waitOnes.contains { isSame(event, as: $0, calendar: calendar) }
        }
    }

    /// The same thing in both places: "Dentist" at 3 in my calendar and "Dentist" at 3 in
    /// wait. Same name (or one inside the other), starting within 10 minutes, or on the
    /// same day for all-day ones. At the same time, a shared real word is enough too:
    /// "ADHD follow up with Dr. Cynthia" and "Circle Medical appointment with Dr. Cynthia".
    /// wait.'s copy wins.
    static func isSame(_ event: Event, as item: Item, calendar: Calendar) -> Bool {
        guard let start = item.startAt else { return false }
        if event.isAllDay || item.timePrecision != .exact {
            return sameName(event.title, item.title) && calendar.isDate(start, inSameDayAs: event.start)
        }
        guard abs(start.timeIntervalSince(event.start)) <= 10 * 60 else { return false }
        return sameName(event.title, item.title) || sharesWord(event.title, item.title)
    }

    /// Words that say what kind of plan it is, not which one, so they don't count as shared.
    static let commonWords: Set<String> = [
        "with", "and", "the", "for", "from", "about", "into", "at", "to", "of", "my", "our", "your",
        "appointment", "appt", "meeting", "meet", "call", "follow", "followup", "check", "checkup",
        "visit", "session", "class", "lecture", "work", "shift", "lunch", "dinner", "breakfast",
        "brunch", "coffee", "drinks", "party", "date", "time", "zoom", "video", "phone", "chat",
        "sync", "review", "event", "plan", "today", "tomorrow", "weekly", "daily", "monthly",
        "doctor", "office", "hangout", "hang", "talk", "practice", "game", "show", "trip",
    ]

    static func words(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let parts = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(parts.filter { $0.count >= 4 && !commonWords.contains($0) })
    }

    static func sharesWord(_ a: String, _ b: String) -> Bool {
        !words(a).isDisjoint(with: words(b))
    }

    static func sameName(_ a: String, _ b: String) -> Bool {
        let fold: (String) -> String = {
            $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let x = fold(a), y = fold(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        let (short, long) = x.count < y.count ? (x, y) : (y, x)
        return short.count >= 4 && PlanLinks.mentions(short, in: long)
    }

    static func item(for event: Event, area: Item.Area?, calendar: Calendar) -> Item {
        var item = Item(title: event.title.isEmpty ? "Busy" : event.title)
        item.id = prefix + event.calendarId + "|" + event.id
        item.kind = .plan
        item.firmness = .locked
        item.location = event.location
        item.area = area
        item.startAt = event.start
        if event.isAllDay {
            // The calendar ends all-day events at midnight after the last day.
            let last = calendar.date(byAdding: .second, value: -1, to: event.end) ?? event.start
            if calendar.isDate(last, inSameDayAs: event.start) {
                item.timePrecision = .day
            } else {
                item.timePrecision = .range
                item.endAt = calendar.startOfDay(for: last)
            }
        } else {
            item.timePrecision = .exact
            item.endAt = event.end
        }
        // Not mine to finish: never "did it happen?".
        item.reminders = ReminderChoice(nightBefore: false, minutesBefore: [])
        return item
    }

    // MARK: - Used as a schedule

    static func area(of calendarId: String, prefs: Prefs, schedules: [Schedule]) -> Item.Area? {
        guard let scheduleId = prefs.usedAs[calendarId] else { return nil }
        return schedules.first { $0.id == scheduleId }?.area
    }

    /// Schedules whose hours come from a calendar now: their typed-in hours are hidden,
    /// so nothing shows twice.
    static func typed(_ schedules: [Schedule], prefs: Prefs) -> [Schedule] {
        guard prefs.on else { return schedules }
        let linked = Set(prefs.usedAs.values)
        return schedules.filter { !linked.contains($0.id) }
    }

    /// Sounds like work or school: "Starbucks shifts", "Work", "Classes", "BIO 101 lectures".
    static func guess(_ name: String) -> Item.Area? {
        let words = name.lowercased()
        if ["class", "school", "course", "lecture", "semester", "uni", "college", "campus", "lab"]
            .contains(where: { PlanLinks.mentions($0, in: words) || PlanLinks.mentions($0 + "es", in: words)
                || PlanLinks.mentions($0 + "s", in: words) }) {
            return .school
        }
        if ["work", "shift", "job", "rota", "on call", "on-call"]
            .contains(where: { PlanLinks.mentions($0, in: words) || PlanLinks.mentions($0 + "s", in: words) }) {
            return .work
        }
        return nil
    }

    /// The one calendar to ask about on Home ("Are these your Starbucks shifts?"): shown,
    /// sounds like work or school, not used as anything yet, never asked.
    static func toAsk(_ calendars: [Info], prefs: Prefs) -> (Info, Item.Area)? {
        guard prefs.on else { return nil }
        for info in calendars where info.kind == .normal && isShown(info, prefs: prefs)
            && prefs.usedAs[info.id] == nil && !prefs.asked.contains(info.id) {
            if let area = guess(info.title) { return (info, area) }
        }
        return nil
    }

    /// wait. reminds me about this one: I asked for that, and it has no alert of its own.
    static func wantsReminder(_ event: Event, prefs: Prefs) -> Bool {
        prefs.on && prefs.remindsToo && !event.hasAlarm && !event.isAllDay && !event.declined
    }

    /// "Make it a wait. plan": a real plan of mine, same name, time and place. The calendar
    /// copy then hides itself (same name, same time).
    static func asPlan(_ item: Item) -> Item {
        var plan = Item(title: item.title)
        plan.kind = .plan
        plan.firmness = .locked
        plan.timePrecision = item.timePrecision
        plan.startAt = item.startAt
        plan.endAt = item.endAt
        plan.location = item.location
        plan.area = item.area
        return plan
    }
}
