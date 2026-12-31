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
        /// Its own alerts, in minutes before it starts ([30] = "30 min before"). Empty: none.
        var alertMinutes: [Int] = []
        /// Marked "free" in the calendar: shown, not busy.
        var isFree = false
        /// An invite I said no to.
        var declined = false
        /// Its notes, only copied when I make it a wait. plan (never shown or sent anywhere else).
        var notes: String?
        /// How it repeats, when it does in a way wait. can too (every week, every month…).
        var repeatRule: RepeatRule?
        /// Repeats in the calendar (even in a way wait. can't copy).
        var repeats = false

        /// The same for every time a repeating event happens: the id without its start.
        var seriesKey: String {
            guard let cut = id.lastIndex(of: "|") else { return id }
            return String(id[..<cut])
        }
    }

    /// A wait. plan made from a calendar event ("Make it a wait. plan"). Kept on this phone,
    /// so moving the plan never brings the calendar copy back, and wait. can tell me when
    /// the event changes or goes away in the calendar.
    struct Link: Codable, Equatable {
        var planId: String
        var calendarId: String
        /// That one time ("Just this one").
        var eventId: String
        /// Every time it happens ("Every week"); nil for just one.
        var everyTime = false
        var seriesKey: String
        /// What it was when I made the plan (or last said "Keep mine" / "Update").
        var title: String
        var start: Date
        var end: Date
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
        var chatSees = true
        /// "Used as": calendar id → the schedule its events are the hours of.
        var usedAs: [String: String] = [:]
        /// Calendars wait. already asked about ("Are these your Starbucks shifts?").
        var asked: Set<String> = []
        /// "Who lets you know?" → wait.: these calendars' events get wait.'s alerts.
        /// The rest: the Calendar app alerts like always and wait. stays quiet.
        var waitAlerts: Set<String> = []
        /// Colors I picked in wait. (calendar id → 0xRRGGBB). The rest keep the Calendar app's.
        var colors: [String: UInt32] = [:]
        /// Plans made from calendar events.
        var links: [Link] = []

        init() {}

        /// Settings saved by an older wait. are missing newer keys: keep what's there.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? false
            off = try c.decodeIfPresent(Set<String>.self, forKey: .off) ?? []
            turnedOn = try c.decodeIfPresent(Set<String>.self, forKey: .turnedOn) ?? []
            countsBusy = try c.decodeIfPresent(Bool.self, forKey: .countsBusy) ?? true
            chatSees = try c.decodeIfPresent(Bool.self, forKey: .chatSees) ?? true
            usedAs = try c.decodeIfPresent([String: String].self, forKey: .usedAs) ?? [:]
            asked = try c.decodeIfPresent(Set<String>.self, forKey: .asked) ?? []
            waitAlerts = try c.decodeIfPresent(Set<String>.self, forKey: .waitAlerts) ?? []
            colors = try c.decodeIfPresent([String: UInt32].self, forKey: .colors) ?? [:]
            links = try c.decodeIfPresent([Link].self, forKey: .links) ?? []
        }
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
        var kept: [Event] = []
        for event in events where visible.contains(event.calendarId) && !event.declined {
            guard !isLinked(event, prefs: prefs, mine: mine),
                  !waitOnes.contains(where: { isSame(event, as: $0, calendar: calendar) }),
                  // The same event in two of my calendars (an invite in Google and iCloud): once.
                  !kept.contains(where: { isDouble($0, event) })
            else { continue }
            kept.append(event)
        }
        return kept
    }

    /// Two calendars, one event: same name, same start, both all-day or both not.
    static func isDouble(_ a: Event, _ b: Event) -> Bool {
        a.calendarId != b.calendarId && a.isAllDay == b.isAllDay
            && abs(a.start.timeIntervalSince(b.start)) < 60 && sameName(a.title, b.title)
    }

    // MARK: - Plans made from events

    /// A plan of mine was made from it (and it's still there): the calendar copy stays hidden,
    /// wherever I move the plan.
    static func isLinked(_ event: Event, prefs: Prefs, mine: [Item]) -> Bool {
        prefs.links.contains { link in
            link.calendarId == event.calendarId
                && (link.eventId == event.id || (link.seriesKey == event.seriesKey && (link.everyTime || !event.repeats)))
                && planExists(link, mine: mine)
        }
    }

    /// The plan, or (repeating) any one of its series.
    static func planExists(_ link: Link, mine: [Item]) -> Bool {
        mine.contains { ($0.id == link.planId || $0.seriesId == link.planId) && $0.deletedAt == nil }
    }

    /// "Make it a wait. plan": a real plan of mine with the same name, time, place, notes
    /// and alert times (never invitees). Every time: it repeats like the event does.
    static func plan(from event: Event, item: Item, everyTime: Bool) -> (Item, Link) {
        var plan = asPlan(item)
        plan.note = event.notes.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let alerts = event.alertMinutes.filter { $0 >= 0 }
        if !alerts.isEmpty, !event.isAllDay {
            plan.reminders = ReminderChoice(nightBefore: false, minutesBefore: Array(Set(alerts)).sorted(by: >))
        }
        if everyTime { plan.repeatRule = event.repeatRule }
        let link = Link(planId: plan.id, calendarId: event.calendarId, eventId: event.id, everyTime: everyTime,
                        seriesKey: event.seriesKey, title: event.title, start: event.start, end: event.end)
        return (plan, link)
    }

    /// Something to tell me about a plan I made from my calendar.
    enum Change: Equatable {
        /// The event moved or was renamed in the calendar: "Update?"
        case changed(Link, Event)
        /// It's not in the calendar anymore: "Keep it in wait.?"
        case removed(Link)

        var link: Link {
            switch self {
            case .changed(let link, _), .removed(let link): return link
            }
        }
    }

    /// Plans made from one event (not "every time") whose event changed or went away.
    /// Only for upcoming ones, in calendars still shown, within the days wait. reads.
    static func changes(
        _ events: [Event], calendars: [Info], prefs: Prefs, mine: [Item], now: Date, readUntil: Date
    ) -> [Change] {
        guard prefs.on else { return [] }
        let visible = Set(calendars.filter { isShown($0, prefs: prefs) }.map(\.id))
        var out: [Change] = []
        for link in prefs.links where !link.everyTime && visible.contains(link.calendarId) {
            guard planExists(link, mine: mine) else { continue }
            let same = events.first { event in
                event.calendarId == link.calendarId
                    && (event.id == link.eventId || (!event.repeats && event.seriesKey == link.seriesKey))
            }
            if let event = same {
                if event.title != link.title || abs(event.start.timeIntervalSince(link.start)) >= 60
                    || abs(event.end.timeIntervalSince(link.end)) >= 60 {
                    out.append(.changed(link, event))
                }
            } else if link.start > now && link.start < readUntil,
                      // One time of a repeating event that was moved has a new id: not gone.
                      !events.contains(where: { $0.calendarId == link.calendarId && $0.seriesKey == link.seriesKey }) {
                out.append(.removed(link))
            }
        }
        return out
    }

    /// The plan, moved and renamed to match the event again.
    static func updated(_ plan: Item, to event: Event) -> Item {
        var plan = plan
        plan.title = event.title
        if plan.timePrecision == .exact {
            plan.startAt = event.start
            plan.endAt = event.end
        }
        return plan
    }

    /// The link, remembering the event as it is now (after "Update" or "Keep mine").
    static func refreshed(_ link: Link, to event: Event) -> Link {
        var link = link
        link.title = event.title
        link.start = event.start
        link.end = event.end
        link.eventId = event.id
        return link
    }

    /// Calendars "Used as" my work or class hours that aren't on the phone anymore.
    static func lostSchedules(calendars: [Info], prefs: Prefs) -> [String] {
        guard !calendars.isEmpty else { return [] }
        let here = Set(calendars.map(\.id))
        return prefs.usedAs.keys.filter { !here.contains($0) }.sorted()
    }

    /// The same thing in both places: "Dentist" at 3 in my calendar and "Dentist" at 3 in
    /// wait. Same name (or one inside the other), starting within 10 minutes, or on the
    /// same day for all-day ones. At the same time, a shared real word is enough too:
    /// "ADHD follow up with Dr. Cynthia" and "Circle Medical appointment with Dr. Cynthia".
    /// wait.'s copy wins.
    static func isSame(_ event: Event, as item: Item, calendar: Calendar) -> Bool {
        guard let start = item.startAt else { return false }
        if event.isAllDay || item.timePrecision != .exact {
            // The day first: it's cheap, and comparing names isn't. Every event is checked
            // against every plan on each redraw, so a lot of all-day plans (birthdays) froze
            // the app when the name came first.
            return calendar.isDate(start, inSameDayAs: event.start) && sameName(event.title, item.title)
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

    /// Schedules whose hours come from a calendar: on a day that calendar has a timed event,
    /// its events are the hours and the typed-in ones step aside (so nothing shows twice).
    /// On every other day the typed-in hours still count: a calendar with only a few
    /// events never hides a whole work week.
    static func typed(_ schedules: [Schedule], prefs: Prefs, events: [Event], calendars: [Info],
                      calendar: Calendar) -> [Schedule] {
        guard prefs.on, !prefs.usedAs.isEmpty else { return schedules }
        let shown = Set(calendars.filter { isShown($0, prefs: prefs) }.map(\.id))
        var taken: [String: Set<String>] = [:]  // schedule id → days its calendar has events
        for event in events where !event.isAllDay && !event.declined && shown.contains(event.calendarId) {
            guard let id = prefs.usedAs[event.calendarId] else { continue }
            taken[id, default: []].insert(Habits.dayKey(event.start, calendar: calendar))
        }
        return schedules.map { schedule in
            guard let days = taken[schedule.id] else { return schedule }
            var kept = schedule
            kept.shifts.removeAll { days.contains($0.day) }
            kept.offDays = Array(Set(kept.offDays).union(days)).sorted()
            return kept
        }
    }

    /// The calendar a schedule's hours come from, if any ("Hours also come from “Work”").
    static func linkedCalendar(of scheduleId: String, calendars: [Info], prefs: Prefs) -> Info? {
        guard prefs.on else { return nil }
        return calendars.first { prefs.usedAs[$0.id] == scheduleId && isShown($0, prefs: prefs) }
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
        prefs.on && prefs.waitAlerts.contains(event.calendarId) && !event.isAllDay && !event.declined
    }

    /// When wait. lets me know: the event's own alert times, or (none set) my usual ones.
    /// Stand-in id → minutes before; empty means "my usual".
    static func alerts(_ events: [Event], prefs: Prefs) -> [String: [Int]] {
        var out: [String: [Int]] = [:]
        for event in events where wantsReminder(event, prefs: prefs) {
            out[prefix + event.calendarId + "|" + event.id] = event.alertMinutes.filter { $0 >= 0 }
        }
        return out
    }

    /// The color it shows in wait.: mine if I picked one, else the Calendar app's.
    static func color(_ info: Info, prefs: Prefs) -> UInt32 { prefs.colors[info.id] ?? info.color }

    /// "iCloud · Home", "Google · Work": where an event comes from, on its tag.
    static func tag(_ info: Info) -> String {
        let source = info.source.lowercased().contains("gmail") ? "Google" : info.source
        if source.isEmpty || source == info.title { return info.title }
        return source + " · " + info.title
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
