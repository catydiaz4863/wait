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
    /// How I plan: picks which reminders things get (see Reminders).
    var planning: SetupAnswers.Planning = .inBetween
    /// "Did it happen?" this long after an exact start (when there's no end time).
    var checkInAfterStart: TimeInterval = 60 * 60
    /// …or this long after the end time, if there is one.
    var checkInAfterEnd: TimeInterval = 15 * 60
    var daysAhead = 7
    /// iOS keeps at most 64 pending notifications per app; leave room for the lab.
    var maxPending = 60

    /// Yours, from the setup questions.
    /// Things that get a big card also buzz right when they start ("Now · 2:00 PM").
    var startPing: Set<NotificationGroup> = []

    static var standard: NotificationRules {
        var rules = SetupAnswers.current().notificationRules
        rules.startPing = NotificationSettings.current().bigGroups
        return rules
    }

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
    /// On my way · Can't go: a plan with other people (45.1). Moving it is done in the app.
    case sharedPlan = "WAIT_SHARED_PLAN"

    /// Before a plan: the shared one only gets On my way · Can't go.
    static func before(_ item: Item) -> NotificationCategory {
        WaitCardButtons.isShared(item.id) ? .sharedPlan : .reminder
    }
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
    /// Talk about it · Not now ("How'd today go?")
    case sweep = "WAIT_SWEEP"
    /// Talk about it (the evening sweep when nothing's left open)
    case sweepTalk = "WAIT_SWEEP_TALK"
    /// Log it ✓ (at one of my places, a habit's place)
    case atHabit = "WAIT_AT_HABIT"
    /// Undo (a habit My places logged for me)
    case habitLogged = "WAIT_HABIT_LOGGED"
    /// Wake me up ⏰ · No thanks (the night before an important morning plan)
    case wakeOffer = "WAIT_WAKE_OFFER"
    /// "📸 Got next week's schedule?": Snap it / Not yet.
    case scheduleAsk = "WAIT_SCHEDULE_ASK"
    /// I'm up 👀 · 5 more min 😩 (the first, sleepy check-ins)
    case wakeTap = "WAIT_WAKE_TAP"
    /// Reply (later check-ins: a typed answer)
    case wakeType = "WAIT_WAKE_TYPE"
    /// Made it ✓ · Missed it (after a plan I had a wake-up for)
    case madeIt = "WAIT_MADE_IT"
    /// I'm going · Skip it (a maybe plan, a couple of days before)
    case maybe = "WAIT_MAYBE"
    /// ✅ Yes · 🤔 Maybe · ❌ Can't go (a friend's event or an occasion, 36.4)
    case rsvp = "WAIT_RSVP"
    /// ✨ Automatic · ⏭ Next round (a shared plan I move along, running low on time; from the server)
    case planTip = "PLAN_TIP"
    /// ⏭ Next round (everyone on wait. voted on my shared plan; from the server)
    case planNext = "PLAN_NEXT"
    /// 📍 Approve (someone wants my shared plan's address; from the server)
    case planAddress = "PLAN_ADDRESS"
}

struct PlannedNotification: Equatable {
    enum Kind: String {
        case brief, sweep, due, reminder, checkIn, resurface, shift, keep, tomorrow, maybe, wrap, answer, comeBack
    }

    /// Deterministic, so re-planning replaces instead of duplicating.
    let id: String
    let kind: Kind
    let fireDate: Date
    let title: String
    let body: String
    let itemID: String?
    var category: NotificationCategory?
    /// Which Customize row sets how loud it is; nil = always normal.
    var group: NotificationGroup?
    /// Rings even in quiet hours: an alert for a real event (a 5:45 AM shift).
    var ringsInQuiet = false
    /// No sound, no buzz: shows up quietly (a maybe plan).
    var silent = false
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
        schedules: [Schedule] = [],
        answered: [String: Date] = [:],
        phone: [Item] = [],
        phoneReminders: [String: [Int]] = [:],
        wrapWeekly: Bool = false,
        wrapMonthly: Bool = false,
        invited: Set<String> = [],
        answers: [AnswerNeeded] = [],
        workReminders: WorkReminders = WorkReminders(),
        sayHi: Bool = false,
        links: [ThingLink] = []
    ) -> [PlannedNotification] {
        let today = calendar.startOfDay(for: now)
        guard let horizon = calendar.date(byAdding: .day, value: rules.daysAhead, to: today) else { return [] }
        var planned: [PlannedNotification] = []

        // Morning brief and evening sweep for each day.
        for offset in 0..<rules.daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            if let briefAt = calendar.date(bySettingHour: rules.briefHour, minute: rules.briefMinute, second: 0, of: day),
               let brief = brief(items: items + phone, at: briefAt, calendar: calendar) {
                planned.append(brief)
            }
            if let sweepAt = calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: day) {
                // Two at night, one job each: what's tomorrow, then how today went.
                if let tomorrow = tomorrow(items: items, at: sweepAt.addingTimeInterval(-tomorrowBefore),
                                           planning: rules.planning, calendar: calendar, links: links) {
                    planned.append(tomorrow)
                }
                if let sweep = sweep(items: items, at: sweepAt, planning: rules.planning, calendar: calendar) {
                    planned.append(sweep)
                }
            }
        }

        planned += RsvpNotes.nudges(answers, now: now, calendar: calendar)
        planned += WorkDay.nightBefore(
            schedules, today: today, days: rules.daysAhead, sweepHour: rules.sweepHour, sweepMinute: rules.sweepMinute,
            wakes: wakeUps, nightBefore: workReminders.nightBefore, earlyWake: workReminders.earlyWake, calendar: calendar)
            .filter { $0.fireDate > now }
        if workReminders.askNext {
            planned += nextScheduleAsks(schedules, reminders: workReminders, now: now, calendar: calendar)
        }
        planned += wraps(items: items, now: now, weekly: wrapWeekly, monthly: wrapMonthly, calendar: calendar)
        planned += calendarReminders(phone, wanted: phoneReminders, now: now, horizon: horizon, rules: rules,
                                     calendar: calendar)

        for item in items where item.status == .open || item.status == .waiting {
            guard item.timePrecision == .exact, let start = item.startAt else { continue }
            let time = start.formatted(date: .omitted, time: .shortened)
            let title = tagged(item)

            // A maybe on a friend's event or an occasion: reminded nearer the day (36.4).
            if item.firmness == .tentative && invited.contains(item.id) {
                planned += RsvpNotes.maybe(item, now: now, calendar: calendar)
                continue
            }
            // A maybe plan gets one soft ask instead of reminders. "I'm going" makes it real.
            if item.kind == .plan && item.firmness == .tentative {
                if let ask = maybeAsk(item, now: now, calendar: calendar) { planned.append(ask) }
                continue
            }
            // "While you're there: conditioner, eggs" when it's at a store I need things from.
            let errands = PlanLinks.errands(for: item, lists: lists, entries: entries)
                .map { "\nWhile you're there: " + PlanLinks.summary($0.entries) }
                .joined()
            let choice = Reminders.choice(for: item, planning: rules.planning, calendar: calendar)
            let lock = item.firmness == .locked ? " · 🔒 locked" : ""

            // Heads-ups before, and a ping at the time (a to-do's "It's time").
            var times = Set(choice.minutesBefore)
            if rules.startPing.contains(NotificationGroup.of(item)) { times.insert(0) }
            for minutes in times.sorted(by: >) {
                let at = start.addingTimeInterval(-TimeInterval(minutes * 60))
                if minutes == 0 && item.kind != .plan {
                    planned.append(PlannedNotification(
                        id: "\(idPrefix)due.\(item.id)",
                        kind: .due,
                        fireDate: at,
                        title: title,
                        body: "It's time · \(time)" + errands,
                        itemID: item.id,
                        category: .due))
                } else {
                    planned.append(PlannedNotification(
                        id: "\(idPrefix)remind.\(item.id).\(minutes)",
                        kind: .reminder,
                        fireDate: at,
                        title: title,
                        body: (minutes == 0 ? "Now · \(time)" : "\(Self.leadText(TimeInterval(minutes * 60))) · \(time)")
                            + (item.kind == .plan ? lock : "") + errands,
                        itemID: item.id,
                        category: .before(item)))
                }
            }

            // "Keep reminding me": again and again until I answer.
            if let every = item.keepReminding, !KeepRemindingAnswers.isAnswered(item, in: answered) {
                let times = Reminders.keepTimes(
                    for: item, every: every, choice: choice, now: now, rules: rules, calendar: calendar)
                let again = every == 60 ? "in an hour" : "in \(every) min"
                for (index, at) in times.enumerated() {
                    let body: String
                    if item.kind == .plan {
                        let left = Int((start.timeIntervalSince(at) / 60).rounded())
                        body = left <= 0 ? "Now · \(time)" : "\(Self.leadText(TimeInterval(left * 60))) · \(time)"
                    } else {
                        body = "Still open. I'll ask again \(again)."
                    }
                    planned.append(PlannedNotification(
                        id: "\(idPrefix)keep.\(item.id).\(index)",
                        kind: .keep,
                        fireDate: at,
                        title: title,
                        body: body,
                        itemID: item.id,
                        category: item.kind == .plan ? .before(item) : .due))
                }
            }

            guard item.kind == .plan else { continue }

            // "Did it happen?" after (not for loose planners), or "Did you make it?" after a wake-up.
            let hadWakeUp = wakeUps.contains(item.id)
            if hadWakeUp || Reminders.asksAfter(planning: rules.planning) {
                let checkInAt = item.endAt.map { $0.addingTimeInterval(rules.checkInAfterEnd) }
                    ?? start.addingTimeInterval(rules.checkInAfterStart)
                planned.append(PlannedNotification(
                    id: "\(idPrefix)checkin.\(item.id)",
                    kind: .checkIn,
                    fireDate: checkInAt,
                    title: item.title,
                    body: hadWakeUp ? "Did you make it?" : "Did it happen?",
                    itemID: item.id,
                    category: hadWakeUp ? .madeIt : .checkIn))
            }

            // The night before an important morning plan: "Want me to wake you?"
            if !hadWakeUp, WakeUps.offers(), WakeUps.isCandidate(item, calendar: calendar),
               let offerAt = WakeUps.offerAt(for: item, now: now, calendar: calendar) {
                let wakeAt = WakeUps.defaultWakeAt(for: start, calendar: calendar)
                    .formatted(date: .omitted, time: .shortened)
                planned.append(PlannedNotification(
                    id: "\(idPrefix)wakeoffer.\(item.id)",
                    kind: .reminder,
                    fireDate: offerAt,
                    title: "\(item.title) tomorrow at \(time)",
                    body: "Want me to wake you at \(wakeAt)?",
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

        // How loud each one is follows its row in Customize.
        let groups = Dictionary(items.map { ($0.id, NotificationGroup.of($0)) }, uniquingKeysWith: { first, _ in first })
        for index in planned.indices {
            switch planned[index].kind {
            case .brief: planned[index].group = .brief
            case .sweep, .tomorrow: planned[index].group = .sweep
            case .due, .reminder, .keep, .checkIn:
                planned[index].group = planned[index].itemID.flatMap { groups[$0] }
            case .resurface, .shift, .maybe, .wrap, .answer, .comeBack: break
            }
        }

        let kept = planned
            .filter { note in
                // A time I picked myself rings even in quiet hours.
                note.fireDate > now && note.fireDate < horizon
                    && (note.kind == .due || note.ringsInQuiet || !rules.isQuiet(note.fireDate, calendar: calendar))
            }
            .sorted { $0.fireDate < $1.fireDate }
        // One slot is kept for "wanna talk about your week?" (N4).
        guard sayHi, let hi = Self.comeBack(today: today, rules: rules, calendar: calendar),
              hi.fireDate > now, !rules.isQuiet(hi.fireDate, calendar: calendar) else {
            return Array(kept.prefix(rules.maxPending))
        }
        return Array(kept.prefix(rules.maxPending - 1)) + [hi]
    }

    static let comeBackID = idPrefix + "comeback"

    /// Reminders are only planned a week ahead, and only while the app gets opened. If I
    /// haven't opened it in six days, wait. says hi the evening before they run out (N4).
    /// It's planned again every time, so it moves out each time I open the app.
    static func comeBack(today: Date, rules: NotificationRules, calendar: Calendar) -> PlannedNotification? {
        guard let day = calendar.date(byAdding: .day, value: max(rules.daysAhead - 1, 1), to: today),
              let fire = calendar.date(bySettingHour: rules.sweepHour, minute: rules.sweepMinute, second: 0, of: day)
        else { return nil }
        return PlannedNotification(
            id: comeBackID, kind: .comeBack, fireDate: fire,
            title: "wait.",
            body: "Haven't heard from you in a bit. Wanna talk about your week? I'll line up your reminders again.",
            itemID: nil)
    }

    /// "In 1 hour", "In 30 min".
    static func leadText(_ lead: TimeInterval) -> String {
        let minutes = Int(lead / 60)
        if minutes % 60 == 0 { return minutes == 60 ? "In 1 hour" : "In \(minutes / 60) hours" }
        return "In \(minutes) min"
    }

    // MARK: - Work days

    /// "📸 Got next week's schedule?" (38.5), for each schedule that changes week to week.
    static func nextScheduleAsks(
        _ schedules: [Schedule], reminders: WorkReminders, now: Date, calendar: Calendar
    ) -> [PlannedNotification] {
        schedules.compactMap { schedule in
            let adds = reminders.addDays[schedule.id] ?? []
            guard let at = WorkDay.askAt(schedule, addDays: adds, notYetOn: reminders.notYet[schedule.id], now: now,
                                         askHour: WorkReminders.askHour, calendar: calendar) else { return nil }
            return PlannedNotification(
                id: "\(idPrefix)schedask.\(schedule.id)",
                kind: .shift, fireDate: at,
                title: "📸 Got next week’s schedule?",
                body: WorkDay.askBody(addDays: adds),
                itemID: "\(WorkReminders.askPrefix)\(schedule.id)",
                category: .scheduleAsk)
        }
    }

    // MARK: - Calendar events

    /// Events from calendars I set to "wait. lets you know": at the event's own alert times,
    /// or (none set) the ones my own plans get. They ring in quiet hours too: it's a real
    /// event I'd be late for. Never "did it happen?".
    static func calendarReminders(
        _ events: [Item], wanted: [String: [Int]], now: Date, horizon: Date, rules: NotificationRules,
        calendar: Calendar
    ) -> [PlannedNotification] {
        var out: [PlannedNotification] = []
        for event in events {
            guard let own = wanted[event.id], event.timePrecision == .exact, let start = event.startAt,
                  start > now, start < horizon else { continue }
            var asMine = event
            asMine.reminders = nil  // what my planning style would give a set-time plan
            let time = start.formatted(date: .omitted, time: .shortened)
            let times = own.isEmpty
                ? Reminders.choice(for: asMine, planning: rules.planning, calendar: calendar).minutesBefore
                : Array(Set(own)).sorted(by: >)
            for minutes in times {
                let at = start.addingTimeInterval(-TimeInterval(minutes * 60))
                guard at > now else { continue }
                out.append(PlannedNotification(
                    id: "\(idPrefix)remind.\(event.id).\(minutes)",
                    kind: .reminder,
                    fireDate: at,
                    title: event.title,
                    body: (minutes == 0 ? "Now · \(time)" : "\(Self.leadText(TimeInterval(minutes * 60))) · \(time)") + " · 📅",
                    itemID: nil,
                    category: .reminder,
                    ringsInQuiet: true))
            }
        }
        return out
    }

    // MARK: - Brief & sweep

    /// "☀️ Today" with the 3 things that need me first, then "+2 more". Nil when the
    /// day is empty: no notification is better than a useless one.
    static func brief(items: [Item], at date: Date, calendar: Calendar = .current) -> PlannedNotification? {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        guard !agenda.today.isEmpty else { return nil }

        let count = agenda.today.count
        var lines = agenda.today.prefix(briefShows).map { line(for: $0, at: date, calendar: calendar) }
        if count > briefShows { lines.append("+ \(count - briefShows) more") }

        return PlannedNotification(
            id: "\(idPrefix)brief.\(dayKey(date, calendar: calendar))",
            kind: .brief,
            fireDate: date,
            title: "☀️ Today",
            body: lines.joined(separator: "\n"),
            itemID: nil)
    }

    static let briefShows = 3

    // MARK: - Emoji up front

    /// What kind of buzz it is, at a glance: 🚨 can't miss, 🌱 maybe, 📅 a plan, ⏰ a to-do.
    static func emoji(for item: Item) -> String {
        if NotificationGroup.of(item) == .must { return "🚨" }
        if item.firmness == .tentative { return "🌱" }
        return item.kind == .plan ? "📅" : "⏰"
    }

    /// "🚨 Concert". Left alone if the title already starts with an emoji.
    static func tagged(_ item: Item) -> String {
        if let first = item.title.unicodeScalars.first,
           first.properties.isEmojiPresentation || (first.properties.isEmoji && first.value > 0x2000) {
            return item.title
        }
        return "\(emoji(for: item)) \(item.title)"
    }

    // MARK: - Maybe plans

    /// "🌱 Maybe this weekend": a couple of days before, at 6 PM; the day before if
    /// that's gone by; 3 hours before as a last try. Silent.
    static func maybeAsk(_ item: Item, now: Date, calendar: Calendar) -> PlannedNotification? {
        guard let start = item.startAt, start > now else { return nil }
        let day = calendar.startOfDay(for: start)
        let tries = [-2, -1].compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: day)
                .flatMap { calendar.date(bySettingHour: 18, minute: 0, second: 0, of: $0) }
        } + [start.addingTimeInterval(-3 * 3600)]
        guard let at = tries.first(where: { $0 > now && $0 < start }) else { return nil }
        let time = start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return PlannedNotification(
            id: "\(idPrefix)maybe.\(item.id)",
            kind: .maybe,
            fireDate: at,
            title: "🌱 Maybe \(maybeWhen(start, from: at, calendar: calendar))",
            body: "\(item.title) · \(time). Still interested?",
            itemID: item.id,
            category: .maybe,
            silent: true)
    }

    /// "today", "tomorrow", "this weekend", "on Thu".
    static func maybeWhen(_ start: Date, from date: Date, calendar: Calendar) -> String {
        if calendar.isDate(start, inSameDayAs: date) { return "today" }
        if let next = calendar.date(byAdding: .day, value: 1, to: date), calendar.isDate(start, inSameDayAs: next) {
            return "tomorrow"
        }
        if calendar.isDateInWeekend(start),
           let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                              to: calendar.startOfDay(for: start)).day, days < 7 {
            return "this weekend"
        }
        return "on \(start.formatted(.dateTime.weekday(.abbreviated)))"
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

    /// "📅 Tomorrow" comes this long before "How'd today go?".
    static let tomorrowBefore: TimeInterval = 90 * 60

    /// What's tomorrow (the things whose reminders include the night before: all plans
    /// by the hour, early or important ones in between, can't-miss ones when loose).
    static func tomorrowItems(
        items: [Item], at date: Date, planning: SetupAnswers.Planning, calendar: Calendar
    ) -> [Item] {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        return agenda.upcoming
            .first { group in tomorrow.map { calendar.isDate(group.day, inSameDayAs: $0) } ?? false }?
            .items.filter { Reminders.choice(for: $0, planning: planning, calendar: calendar).nightBefore } ?? []
    }

    /// "📅 Tomorrow" with what's on: one job, no counts. Nil when tomorrow's clear.
    static func tomorrow(
        items: [Item], at date: Date, planning: SetupAnswers.Planning = .inBetween, calendar: Calendar = .current,
        links: [ThingLink] = []
    ) -> PlannedNotification? {
        let next = tomorrowItems(items: items, at: date, planning: planning, calendar: calendar)
        guard !next.isEmpty else { return nil }
        var lines = next.prefix(3).map { item in
            let early = item.startAt.map { Reminders.isEarly($0, item: item, calendar: calendar) } ?? false
            // Linked: "· 1 to-do still open" on a plan that still has some.
            let open = Links.stillOpen(for: item, links: links, items: items).map { " · \($0)" } ?? ""
            return line(for: item, at: date, calendar: calendar) + (early ? " (early start)" : "") + open
        }
        if next.count > 3 { lines.append("+ \(next.count - 3) more") }
        return PlannedNotification(
            id: "\(idPrefix)tomorrow.\(dayKey(date, calendar: calendar))",
            kind: .tomorrow,
            fireDate: date,
            title: "📅 Tomorrow",
            body: lines.joined(separator: "\n"),
            itemID: nil)
    }

    /// "🌙 How'd today go?": the only one with "done" counts. Only on a day I had
    /// things. Talk about it · Not now (the check-in stays on Home).
    static func sweep(
        items: [Item], at date: Date, planning: SetupAnswers.Planning = .inBetween, calendar: Calendar = .current
    ) -> PlannedNotification? {
        let agenda = Agenda.build(from: items, now: date, calendar: calendar)
        let done = agenda.doneToday.count
        let left = agenda.today
        guard done > 0 || !left.isEmpty else { return nil }

        var lines: [String] = []
        if done > 0 { lines.append(left.isEmpty ? "\(done) done ✨ All clear." : "\(done) done ✨") }
        if !left.isEmpty {
            let names = left.prefix(3).map(\.title).joined(separator: ", ")
            let more = left.count > 3 ? " +\(left.count - 3) more" : ""
            lines.append("Still open: \(names)\(more)")
        }
        lines.append("Tap to talk it through.")
        return PlannedNotification(
            id: "\(idPrefix)sweep.\(dayKey(date, calendar: calendar))",
            kind: .sweep,
            fireDate: date,
            title: "🌙 How'd today go?",
            body: lines.joined(separator: "\n"),
            itemID: nil,
            category: .sweep)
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

    // MARK: - Your wrap

    /// "🎁 Your week is wrapped" Sunday at 7 PM, "🎁 Your December is wrapped" on the 1st
    /// at 10 AM. Only when there's something to show.
    static func wraps(items: [Item], now: Date, weekly: Bool, monthly: Bool, calendar: Calendar) -> [PlannedNotification] {
        var notes: [PlannedNotification] = []
        if weekly {
            let monday = WaitWidgetData.monday(of: now, calendar: calendar)
            if let sunday = calendar.date(byAdding: .day, value: 6, to: monday),
               let at = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: sunday), at > now {
                let stats = Wrap.stats(.week(start: monday), items: items, now: now, calendar: calendar)
                if stats.done + stats.plans >= 3 {
                    notes.append(PlannedNotification(
                        id: "\(idPrefix)wrap.week.\(dayKey(sunday, calendar: calendar))", kind: .wrap, fireDate: at,
                        title: "🎁 Your week is wrapped", body: "Tap to see your vibe ✨", itemID: nil))
                }
            }
        }
        if monthly {
            let first = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            if let next = calendar.date(byAdding: .month, value: 1, to: first),
               let at = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: next) {
                let stats = Wrap.stats(.month(start: first), items: items, now: now, calendar: calendar)
                if !stats.isEmpty {
                    var style = Date.FormatStyle().month(.wide)
                    style.timeZone = calendar.timeZone
                    notes.append(PlannedNotification(
                        id: "\(idPrefix)wrap.month.\(dayKey(next, calendar: calendar))", kind: .wrap, fireDate: at,
                        title: "🎁 Your \(first.formatted(style)) is wrapped", body: "Your vibe this month ✨ Tap to see it.",
                        itemID: nil))
                }
            }
        }
        return notes
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
