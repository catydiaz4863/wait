import Foundation

/// When notifications may fire. The defaults; the setup questions move them (SetupAnswers).
struct NotificationRules {
    var briefHour = 8
    var briefMinute = 0
    var sweepHour = 20
    var sweepMinute = 0
    /// Nothing fires from quietStart until quietEnd (overnight).
    var quietStartHour = 22
    var quietStartMinute = 0
    var quietEndHour = 7
    var quietEndMinute = 30
    /// How long "⏰ 15 min" pushes a timed to-do.
    var snooze: TimeInterval = 15 * 60
    /// Heads-up before a plan with an exact time.
    var reminderLead: TimeInterval = 60 * 60
    /// "Did it happen?" this long after an exact start (when there's no end time).
    var checkInAfterStart: TimeInterval = 60 * 60
    /// …or this long after the end time, if there is one.
    var checkInAfterEnd: TimeInterval = 15 * 60
    var daysAhead = 7
    /// iOS keeps at most 64 pending notifications per app; leave room for the lab.
    var maxPending = 60

    /// Yours, from the setup questions.
    static var standard: NotificationRules { SetupAnswers.current().notificationRules }

    func isQuiet(_ date: Date, calendar: Calendar) -> Bool {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        let start = quietStartHour * 60 + quietStartMinute
        let end = quietEndHour * 60 + quietEndMinute
        if start > end {
            return minutes >= start || minutes < end
        }
        return minutes >= start && minutes < end
    }
}

/// Which buttons a notification shows (registered in NotificationManager).
enum NotificationCategory: String {
    /// Done · Tomorrow · Drop it · Add a note
    case checkIn = "WAIT_CHECKIN"
    /// Move to tomorrow · Can't make it
    case reminder = "WAIT_REMINDER"
    /// Done · 15 min · Tomorrow (a timed to-do, at its time)
    case due = "WAIT_DUE"
    /// Done · Not now · Drop it
    case resurface = "WAIT_RESURFACE"
    /// Keep it · Drop it
    case lastCall = "WAIT_LAST_CALL"
    /// Got it · Still waiting · Drop it
    case waiting = "WAIT_WAITING"
    /// Settled · Not yet · Drop it
    case money = "WAIT_MONEY"
    /// Talk about it · Carry it all · Let the nice stuff go
    case sweep = "WAIT_SWEEP"
    /// Talk about it (the evening sweep when nothing's left open)
    case sweepTalk = "WAIT_SWEEP_TALK"
    /// Log it ✓ (at one of my places, a habit's place)
    case atHabit = "WAIT_AT_HABIT"
    /// Undo (a habit My places logged for me)
    case habitLogged = "WAIT_HABIT_LOGGED"
    /// Wake me up ⏰ · No thanks (the night before an important morning plan)
    case wakeOffer = "WAIT_WAKE_OFFER"
    /// I'm up 👀 · 5 more min 😩 (the first, sleepy check-ins)
    case wakeTap = "WAIT_WAKE_TAP"
    /// Reply (later check-ins: a typed answer)
    case wakeType = "WAIT_WAKE_TYPE"
    /// Made it ✓ · Missed it (after a plan I had a wake-up for)
    case madeIt = "WAIT_MADE_IT"
}

struct PlannedNotification: Equatable {
    enum Kind: String {
        case brief, sweep, due, reminder, checkIn, resurface, shift
    }

    /// Deterministic, so re-planning replaces instead of duplicating.
    let id: String
    let kind: Kind
    let fireDate: Date
    let title: String
    let body: String
    let itemID: String?
    var category: NotificationCategory?
}

/// Decides every notification for the coming days from the current items.
/// Pure logic: no iOS APIs, fully unit-tested. Re-run after every change.
enum NotificationPlanner {
    static let idPrefix = "wait."

    static func plan(
        items: [Item],
        now: Date,
        rules: NotificationRules = .standard,
        calendar: Calendar = .current,
        lists: [ItemList] = [],
        entries: [ListEntry] = [],
        memories: [Memory] = [],
        wakeUps: Set<String> = [],
        schedules: [Schedule] = []
    ) -> [PlannedNotification] {
        let today = calendar.startOfDay(for: now)
        guard let horizon = calendar.date(byAdding: .day, value: rules.daysAhead, to: today) else { return [] }
        var planned: [PlannedNotification] = []

        // Morning brief and evening sweep for each day.
        for offset in 0..<rules.daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            if let briefAt = calendar.date(bySettingHour: rules.briefHour, minute: rules.briefMinute, second: 0, of: day),
               let brief = brief(items: items, at: briefAt, calendar: calendar) {
                planned.append(brief)
            }
            if let sweepAt = calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: day),
               let sweep = sweep(items: items, at: sweepAt, calendar: calendar) {
                planned.append(sweep)
            }
        }

        planned += shiftHeadsUps(schedules, today: today, rules: rules, calendar: calendar)

        for item in items where item.status == .open || item.status == .waiting {
            guard item.timePrecision == .exact, let start = item.startAt else { continue }
            let time = start.formatted(date: .omitted, time: .shortened)
            // "While you're there: conditioner, eggs" when it's at a store I need things from.
            let errands = PlanLinks.errands(for: item, lists: lists, entries: entries)
                .map { "\nWhile you're there: " + PlanLinks.summary($0.entries) }
                .joined()

            // A to-do with a time ("dishes in an hour"): a ping right at that time. An
            // important one (an appointment, a bill, a call I can't miss) also gets the
            // heads-up before, like a plan, so the ping isn't the first I hear of it.
            guard item.kind == .plan else {
                if item.importance == .must, start.addingTimeInterval(-rules.reminderLead) > now {
                    planned.append(PlannedNotification(
                        id: "\(idPrefix)remind.\(item.id)",
                        kind: .reminder,
                        fireDate: start.addingTimeInterval(-rules.reminderLead),
                        title: item.title,
                        body: "\(Self.leadText(rules.reminderLead)) · \(time)" + errands,
                        itemID: item.id,
                        category: .reminder))
                }
                planned.append(PlannedNotification(
                    id: "\(idPrefix)due.\(item.id)",
                    kind: .due,
                    fireDate: start,
                    title: item.title,
                    body: "It's time · \(time)" + errands,
                    itemID: item.id,
                    category: .due))
                continue
            }

            // A plan: heads-up before, "did it happen?" after.

            planned.append(PlannedNotification(
                id: "\(idPrefix)remind.\(item.id)",
                kind: .reminder,
                fireDate: start.addingTimeInterval(-rules.reminderLead),
                title: item.title,
                body: "\(Self.leadText(rules.reminderLead)) · \(time)" + (item.firmness == .locked ? " · 🔒 can't miss" : "") + errands,
                itemID: item.id,
                category: .reminder))

            let checkInAt = item.endAt.map { $0.addingTimeInterval(rules.checkInAfterEnd) }
                ?? start.addingTimeInterval(rules.checkInAfterStart)
            let hadWakeUp = wakeUps.contains(item.id)
            planned.append(PlannedNotification(
                id: "\(idPrefix)checkin.\(item.id)",
                kind: .checkIn,
                fireDate: checkInAt,
                title: item.title,
                body: hadWakeUp ? "Did you make it?" : "Did it happen?",
                itemID: item.id,
                category: hadWakeUp ? .madeIt : .checkIn))

            // The night before an important morning plan: "Want me to wake you?"
            if !hadWakeUp, WakeUps.isCandidate(item, calendar: calendar),
               let offerAt = WakeUps.offerAt(for: item, now: now, calendar: calendar) {
                let wakeAt = WakeUps.defaultWakeAt(for: start, calendar: calendar)
                    .formatted(date: .omitted, time: .shortened)
                planned.append(PlannedNotification(
                    id: "\(idPrefix)wakeoffer.\(item.id)",
                    kind: .reminder,
                    fireDate: offerAt,
                    title: "\(item.title) tomorrow at \(time)",
                    body: "Want me to wake you at \(wakeAt)? I'll stay with you till you're up.",
                    itemID: item.id,
                    category: .wakeOffer))
            }
        }

        // "Pack for Miami?" the evening before a trip, with my packing list.
        for item in items where item.status == .open {
            guard let packing = PlanLinks.packing(for: item, lists: lists, entries: entries),
                  let at = PlanLinks.packingNudge(for: item, now: now, calendar: calendar) else { continue }
            let count = packing.entries.count
            planned.append(PlannedNotification(
                id: "\(idPrefix)pack.\(item.id)",
                kind: .reminder,
                fireDate: at,
                title: "Pack for \(item.title)?",
                body: "\(count == 1 ? "1 thing" : "\(count) things") on \(packing.list.name): "
                    + PlanLinks.summary(packing.entries),
                itemID: item.id))
        }

        // Deadlines: the evening before and the morning of. Two pings, not a countdown.
        for item in items where item.status == .open || item.status == .waiting {
            guard let due = item.dueAt else { continue }
            let progress = Deadlines.progress(of: item, among: items)
            let left = progress.total - progress.done
            let sessions = left > 0 ? " · \(left == 1 ? "1 work session" : "\(left) work sessions") left" : ""
            let dueTime = due.formatted(date: .omitted, time: .shortened)
            let dueDay = calendar.startOfDay(for: due)
            if let eve = calendar.date(byAdding: .day, value: -1, to: dueDay),
               let at = calendar.date(bySettingHour: rules.sweepHour - 1, minute: 0, second: 0, of: eve) {
                planned.append(PlannedNotification(
                    id: "\(idPrefix)duesoon.\(item.id)",
                    kind: .reminder,
                    fireDate: at,
                    title: item.title,
                    body: "Due tomorrow · \(dueTime)" + sessions,
                    itemID: item.id))
            }
            // A class I know runs long: one more, kind nudge two days out.
            if let course = Effort.course(of: item), Effort.isHard(course, memories: memories),
               let early = calendar.date(byAdding: .day, value: -2, to: dueDay),
               let at = calendar.date(bySettingHour: rules.sweepHour - 1, minute: 0, second: 0, of: early) {
                planned.append(PlannedNotification(
                    id: "\(idPrefix)duehead.\(item.id)",
                    kind: .reminder,
                    fireDate: at,
                    title: item.title,
                    body: "Due \(due.formatted(.dateTime.weekday(.abbreviated))) · \(dueTime)" + sessions
                        + "\n\(course) tends to take longer, so a head start helps.",
                    itemID: item.id))
            }
            if let at = calendar.date(bySettingHour: rules.briefHour + 1, minute: 0, second: 0, of: dueDay),
               at < due.addingTimeInterval(-3600) {
                planned.append(PlannedNotification(
                    id: "\(idPrefix)duetoday.\(item.id)",
                    kind: .reminder,
                    fireDate: at,
                    title: item.title,
                    body: "Due today · \(dueTime)",
                    itemID: item.id))
            }
        }

        // Spaced check-ins for undated and leftover things (see Resurfacing).
        for item in items where item.status == .open || item.status == .waiting {
            guard let next = item.nextCheckAt,
                  let resurface = resurfacing(item, at: next, calendar: calendar) else { continue }
            planned.append(resurface)
        }

        return Array(
            planned
                .filter { note in
                    // A time I picked myself rings even in quiet hours.
                    note.fireDate > now && note.fireDate < horizon
                        && (note.kind == .due || !rules.isQuiet(note.fireDate, calendar: calendar))
                }
                .sorted { $0.fireDate < $1.fireDate }
                .prefix(rules.maxPending))
    }

    /// "In 1 hour", "In 30 min".
    static func leadText(_ lead: TimeInterval) -> String {
        let minutes = Int(lead / 60)
        if minutes % 60 == 0 { return minutes == 60 ? "In 1 hour" : "In \(minutes / 60) hours" }
        return "In \(minutes) min"
    }

    // MARK: - Work days

    /// "You're working today · Hospital 7 AM – 7 PM" for hours that change (shifts,
    /// rotations, a one-off change): at the morning brief if that's at least an hour
    /// before it starts, else the evening before. Same-every-week hours need no reminder.
    static func shiftHeadsUps(
        _ schedules: [Schedule], today: Date, rules: NotificationRules, calendar: Calendar
    ) -> [PlannedNotification] {
        var out: [PlannedNotification] = []
        for offset in 0...rules.daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let key = dayKey(day, calendar: calendar)
            for schedule in schedules where schedule.deletedAt == nil {
                let changed = schedule.shifts.contains { $0.day == key }
                guard schedule.kind != .weekly || changed,
                      let hours = Schedules.hours(schedule, on: day, calendar: calendar).min(by: { $0.start < $1.start }),
                      let start = calendar.date(byAdding: .minute, value: hours.start, to: day),
                      let briefAt = calendar.date(bySettingHour: rules.briefHour, minute: rules.briefMinute, second: 0, of: day),
                      let eveningBefore = calendar.date(byAdding: .day, value: -1, to: day)
                          .flatMap({ calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: $0) })
                else { continue }
                let inMorning = briefAt <= start.addingTimeInterval(-60 * 60)
                let when = inMorning ? "today" : "tomorrow"
                out.append(PlannedNotification(
                    id: "\(idPrefix)shift.\(schedule.id).\(key)",
                    kind: .shift,
                    fireDate: inMorning ? briefAt : eveningBefore,
                    title: schedule.area == .school ? "School \(when)" : "You're working \(when)",
                    body: "\(schedule.name) · \(Schedules.clock(hours.start, hours.end))",
                    itemID: nil))
            }
        }
        return out
    }

    // MARK: - Brief & sweep

    /// "Today · 3 things" with the first few lines. Nil when the day is empty:
    /// no notification is better than a useless one.
    static func brief(items: [Item], at date: Date, calendar: Calendar = .current) -> PlannedNotification? {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        guard !agenda.today.isEmpty else { return nil }

        let count = agenda.today.count
        var lines = agenda.today.prefix(4).map { line(for: $0, at: date, calendar: calendar) }
        if count > 4 { lines.append("+\(count - 4) more") }

        return PlannedNotification(
            id: "\(idPrefix)brief.\(dayKey(date, calendar: calendar))",
            kind: .brief,
            fireDate: date,
            title: count == 1 ? "Today · 1 thing" : "Today · \(count) things",
            body: lines.joined(separator: "\n"),
            itemID: nil)
    }

    /// "Still on your list?", "Still waiting on Priya?", "Still want to do this?"…
    static func resurfacing(
        _ item: Item, at date: Date, rules: ResurfaceRules = .standard, calendar: Calendar
    ) -> PlannedNotification? {
        let body: String
        let category: NotificationCategory

        switch Resurfacing.track(for: item, now: date, calendar: calendar) {
        case .none:
            return nil
        case .nice:
            if item.resurfaceCount >= rules.lastNiceAsk {
                body = "Still want to do this?"
                category = .lastCall
            } else {
                body = "Still on your list."
                category = .resurface
            }
        case .must:
            body = "Still needs to happen."
            category = .resurface
        case .overdueMust:
            let since = item.startAt.map { ItemFormat.shortDay($0, now: date, calendar: calendar) } ?? "a while"
            body = "Carried over since \(since). Still on?"
            category = .checkIn
        case .waiting:
            if let who = item.waitingOn, !who.isEmpty {
                body = "Still waiting on \(who)?"
            } else {
                body = "Still waiting?"
            }
            category = .waiting
        case .money:
            body = "Still open. Settled yet?"
            category = .money
        }

        return PlannedNotification(
            id: "\(idPrefix)resurface.\(item.id)",
            kind: .resurface,
            fireDate: date,
            title: item.title,
            body: body,
            itemID: item.id,
            category: category)
    }

    /// What got done, what's left, and any can't-miss plans tomorrow.
    static func sweep(items: [Item], at date: Date, calendar: Calendar = .current) -> PlannedNotification? {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        let done = agenda.doneToday.count
        let left = agenda.today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        let tomorrowLocked = agenda.upcoming
            .first { group in tomorrow.map { calendar.isDate(group.day, inSameDayAs: $0) } ?? false }?
            .items.filter { $0.firmness == .locked } ?? []

        guard done > 0 || !left.isEmpty || !tomorrowLocked.isEmpty else { return nil }

        var lines: [String] = []
        if left.isEmpty {
            if done > 0 { lines.append("All clear. Nice.") }
        } else {
            let names = left.prefix(3).map(\.title).joined(separator: ", ")
            let more = left.count > 3 ? " +\(left.count - 3) more" : ""
            lines.append("Still open: \(names)\(more)")
        }
        if !tomorrowLocked.isEmpty {
            let plans = tomorrowLocked.map { line(for: $0, at: date, calendar: calendar) }.joined(separator: ", ")
            lines.append("Tomorrow: \(plans)")
        }
        if agenda.doneThisWeek > done {
            lines.append("\(agenda.doneThisWeek) done in the last 7 days")
        }

        return PlannedNotification(
            id: "\(idPrefix)sweep.\(dayKey(date, calendar: calendar))",
            kind: .sweep,
            fireDate: date,
            title: done == 0 ? "How'd today go?" : (done == 1 ? "1 thing done today ✨" : "\(done) things done today ✨"),
            body: lines.joined(separator: "\n"),
            itemID: nil,
            category: left.isEmpty ? .sweepTalk : .sweep)
    }

    /// One line per item: "11:00 AM · Brunch with Maya", "🔒 Concert", "Pay rent · since Tue".
    static func line(for item: Item, at date: Date, calendar: Calendar) -> String {
        let lock = item.firmness == .locked ? "🔒 " : ""
        if item.isOverdue(now: date, calendar: calendar), let start = item.startAt {
            return "\(lock)\(item.title) · since \(ItemFormat.shortDay(start, now: date, calendar: calendar))"
        }
        if let time = ItemFormat.timeLabel(for: item, now: date, showsDay: false, calendar: calendar), !time.isEmpty {
            return "\(time) · \(lock)\(item.title)"
        }
        return "\(lock)\(item.title)"
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
