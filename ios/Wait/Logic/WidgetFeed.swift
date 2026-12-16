import Foundation

/// Builds what the widgets show from my items, my phone's calendar and my work
/// schedules. Pure, so it's tested; `WidgetFeed.publish` saves it for the widgets.
enum WidgetFeed {
    static func snapshot(
        items: [Item],
        phone: [Item] = [],
        schedules: [Schedule] = [],
        now: Date,
        accent: Int,
        calendar: Calendar = .current
    ) -> WaitWidgetData.Snapshot {
        let today = calendar.startOfDay(for: now)
        let agenda = Agenda.build(from: items + phone, now: now, calendar: calendar)
        let phoneIDs = Set(phone.map(\.id))

        func entry(_ item: Item, on day: Date) -> WaitWidgetData.Entry {
            let timed = item.timePrecision == .exact
            // Carried over from an earlier day: today, anytime.
            let start = timed ? item.startAt.flatMap { calendar.isDate($0, inSameDayAs: day) ? $0 : nil } : nil
            return WaitWidgetData.Entry(
                id: item.id,
                title: item.title,
                kind: item.kind == .plan ? .plan : .todo,
                day: day,
                start: start,
                end: start == nil ? nil : item.endAt,
                // A trip or a day-long plan: on top, no time.
                allDay: item.kind == .plan && !timed,
                place: (item.place?.name ?? item.location).flatMap { $0.isEmpty ? nil : $0 },
                must: NotificationGroup.of(item) == .must,
                maybe: item.firmness == .tentative,
                fromPhone: phoneIDs.contains(item.id))
        }

        var entries = agenda.today.map { entry($0, on: today) }
        for group in agenda.upcoming {
            entries += group.items.map { entry($0, on: calendar.startOfDay(for: group.day)) }
        }
        let horizon = calendar.date(byAdding: .day, value: 8, to: today) ?? today
        for block in Schedules.blocks(schedules, from: today, to: horizon, calendar: calendar) {
            entries.append(WaitWidgetData.Entry(
                id: "\(block.scheduleId).\(Int(block.start.timeIntervalSince1970))",
                title: block.name, kind: .shift, day: calendar.startOfDay(for: block.start),
                start: block.start, end: block.end))
        }

        // Done per day, this week and last.
        let monday = WaitWidgetData.monday(of: now, calendar: calendar)
        var done: [String: Int] = [:]
        for item in items where item.status == .done {
            guard let at = item.completedAt, at >= monday else { continue }
            done[WaitWidgetData.dayKey(at, calendar: calendar), default: 0] += 1
        }

        // How busy each day is, this Monday through next Sunday.
        let shiftDays = Set(Schedules.blocks(
            schedules, from: monday, to: calendar.date(byAdding: .day, value: 14, to: monday) ?? monday,
            calendar: calendar).map { calendar.startOfDay(for: $0.start) })
        let week: [WaitWidgetData.DayBars] = (0..<14).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return nil }
            let on = (items + phone).filter { item in
                item.status != .dropped && item.startAt.map { calendar.isDate($0, inSameDayAs: day) } == true
            }
            return WaitWidgetData.DayBars(
                day: day,
                plans: on.filter { $0.kind == .plan }.count,
                todos: on.filter { $0.kind != .plan }.count,
                shift: shiftDays.contains(day))
        }

        return WaitWidgetData.Snapshot(made: now, entries: entries, done: done, week: week, accent: accent)
    }
}
