import EventKit
import Foundation
import Observation
import UIKit

/// Reads the phone's calendars (read only) for Settings → Calendars, Home and the
/// calendar. Events stay on this phone: never saved by wait. and never synced.
/// iPhone tells us when anything changes, and we read again. See Logic/CalendarMirror.swift.
/// Used from the main thread only (views, and the store they call).
@Observable
final class CalendarService {
    static let shared = CalendarService()

    private let eventStore = EKEventStore()
    private static let prefsKey = "calendarPrefs"
    /// Read from a week back to two months ahead.
    private static let daysBack = 7
    private static let daysAhead = 62

    private(set) var calendars: [CalendarMirror.Info] = []
    private(set) var events: [CalendarMirror.Event] = []
    private(set) var status = EKEventStore.authorizationStatus(for: .event)
    /// Goes up every time events are read again (the calendar redraws on it).
    private(set) var version = 0
    var prefs: CalendarMirror.Prefs {
        didSet {
            guard prefs != oldValue else { return }
            save()
            refresh()
            replan()
        }
    }

    /// Set once set up: re-planning from inside `init` would read `shared` while it's being made.
    @ObservationIgnored private var ready = false

    var hasAccess: Bool { status == .fullAccess }
    /// Said no (or it's restricted): only iPhone Settings can turn it back on.
    var isDenied: Bool { status == .denied || status == .restricted || status == .writeOnly }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.prefsKey),
           let saved = try? JSONDecoder().decode(CalendarMirror.Prefs.self, from: data) {
            prefs = saved
        } else {
            prefs = CalendarMirror.Prefs()
        }
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: eventStore, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
        refresh()
        ready = true
    }

    /// Asks the iPhone (only the first time; after a no, iPhone Settings decides).
    /// Turns "Show my calendar" on when allowed.
    @MainActor @discardableResult
    func connect() async -> Bool {
        let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
        status = EKEventStore.authorizationStatus(for: .event)
        if granted {
            prefs.on = true
            eventStore.reset()  // pick up the calendars it can see now
        }
        refresh()
        return granted
    }

    /// iPhone Settings → wait., to turn access back on.
    @MainActor
    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    /// Reads calendars and events again (cheap: the phone keeps them locally).
    func refresh() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else {
            calendars = []
            events = []
            version += 1
            return
        }
        let phoneCalendars = eventStore.calendars(for: .event)
        calendars = phoneCalendars.map(Self.info).sorted { a, b in
            if (a.kind == .normal) != (b.kind == .normal) { return a.kind == .normal }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        guard prefs.on else {
            events = []
            version += 1
            return
        }
        let shown = phoneCalendars.filter { calendar in
            calendars.first { $0.id == calendar.calendarIdentifier }.map { CalendarMirror.isShown($0, prefs: prefs) } ?? false
        }
        let today = Calendar.current.startOfDay(for: Date())
        guard !shown.isEmpty,
              let from = Calendar.current.date(byAdding: .day, value: -Self.daysBack, to: today),
              let to = Calendar.current.date(byAdding: .day, value: Self.daysAhead, to: today) else {
            events = []
            version += 1
            return
        }
        let predicate = eventStore.predicateForEvents(withStart: from, end: to, calendars: shown)
        let read = eventStore.events(matching: predicate).map(Self.event)
        let changed = read != events
        events = read
        version += 1
        if changed { replan() }
    }

    /// The rundown and wait. reminders include calendar events: plan them again.
    private func replan() {
        guard ready else { return }
        NotificationScheduler.shared.reschedule(items: ItemStore.shared.items)
    }

    /// The color of the calendar a stand-in came from.
    func color(of item: Item) -> UInt32? {
        info(of: item).map { CalendarMirror.color($0, prefs: prefs) }
    }

    /// The phone's event a stand-in shows.
    func event(of item: Item) -> CalendarMirror.Event? {
        guard let id = CalendarMirror.calendarId(of: item) else { return nil }
        let rest = String(item.id.dropFirst(CalendarMirror.prefix.count + id.count + 1))
        return events.first { $0.calendarId == id && $0.id == rest }
    }

    func info(of item: Item) -> CalendarMirror.Info? {
        guard let id = CalendarMirror.calendarId(of: item) else { return nil }
        return calendars.first { $0.id == id }
    }

    // MARK: - From EventKit

    private static func info(_ calendar: EKCalendar) -> CalendarMirror.Info {
        var kind = CalendarMirror.Info.Kind.normal
        if calendar.type == .birthday {
            kind = .birthdays
        } else if calendar.type == .subscription && calendar.title.lowercased().contains("holiday") {
            kind = .holidays
        }
        return CalendarMirror.Info(id: calendar.calendarIdentifier, title: calendar.title,
                                   source: calendar.source?.title ?? "", color: hex(calendar.cgColor), kind: kind)
    }

    private static func event(_ event: EKEvent) -> CalendarMirror.Event {
        let start: Date = event.startDate ?? Date()
        let end: Date = event.endDate ?? start
        let me = event.attendees?.first { $0.isCurrentUser }
        let base = event.eventIdentifier ?? event.calendarItemIdentifier
        return CalendarMirror.Event(
            id: base + "|" + String(Int(start.timeIntervalSince1970)),
            calendarId: event.calendar?.calendarIdentifier ?? "",
            title: event.title ?? "",
            start: start, end: end,
            isAllDay: event.isAllDay,
            location: event.location.flatMap { $0.isEmpty ? nil : $0 },
            alertMinutes: (event.alarms ?? []).compactMap { alarm in
                // Most alerts are "30 min before"; a few are a set time (that day at 9 AM).
                if let date = alarm.absoluteDate { return Int(start.timeIntervalSince(date) / 60) }
                return Int(-alarm.relativeOffset / 60)
            },
            isFree: event.availability == .free,
            declined: me?.participantStatus == .declined,
            notes: event.notes,
            repeatRule: event.recurrenceRules?.first.flatMap(Self.rule),
            repeats: event.hasRecurrenceRules)
    }

    /// The calendar's "repeat" as wait.'s, when wait. can do the same (most can).
    private static func rule(_ rule: EKRecurrenceRule) -> RepeatRule? {
        let unit: RepeatRule.Unit
        switch rule.frequency {
        case .daily: unit = .day
        case .weekly: unit = .week
        case .monthly: unit = .month
        case .yearly: unit = .year
        @unknown default: return nil
        }
        // "The 2nd Tuesday" and the like: wait. can't repeat that way, so it's just this one.
        if rule.setPositions?.isEmpty == false || rule.daysOfTheWeek?.contains(where: { $0.weekNumber != 0 }) == true {
            return nil
        }
        let weekdays = rule.daysOfTheWeek?.map { $0.dayOfTheWeek.rawValue }
        return RepeatRule(every: max(rule.interval, 1), unit: unit,
                          weekdays: unit == .week && weekdays?.isEmpty == false ? weekdays : nil,
                          monthDay: unit == .month ? rule.daysOfTheMonth?.first?.intValue : nil,
                          until: rule.recurrenceEnd?.endDate)
    }

    // MARK: - Plans made from events

    /// The last day wait. reads (past it, an event isn't "gone", just not read yet).
    var readUntil: Date {
        let today = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .day, value: Self.daysAhead, to: today) ?? today
    }

    /// "Make it a wait. plan": a copy of mine, linked so the calendar copy stays hidden.
    func makePlan(from item: Item, everyTime: Bool, store: ItemStore) {
        guard let event = event(of: item) else {
            store.add(CalendarMirror.asPlan(item))
            return
        }
        let (plan, link) = CalendarMirror.plan(from: event, item: item, everyTime: everyTime)
        store.add(plan)
        // Links whose plan is gone aren't needed anymore.
        let kept = prefs.links.filter { CalendarMirror.planExists($0, mine: store.items) }
        prefs.links = kept + [link]
    }

    /// "Update": my plan matches the calendar again.
    func update(_ change: CalendarMirror.Change, store: ItemStore) {
        guard case .changed(let link, let event) = change else { return }
        if let plan = latestPlan(link, store: store) { store.update(CalendarMirror.updated(plan, to: event)) }
        replace(link, with: CalendarMirror.refreshed(link, to: event))
    }

    /// "Keep mine": my plan stays as it is, and wait. stops asking about this change.
    func keepMine(_ change: CalendarMirror.Change) {
        switch change {
        case .changed(let link, let event): replace(link, with: CalendarMirror.refreshed(link, to: event))
        case .removed(let link): prefs.links.removeAll { $0 == link }
        }
    }

    /// "Remove it": gone from the calendar, so gone from wait. too.
    func removePlan(_ change: CalendarMirror.Change, store: ItemStore) {
        let link = change.link
        if let plan = latestPlan(link, store: store) { store.drop(plan) }
        prefs.links.removeAll { $0 == link }
    }

    /// "Used as" a calendar that isn't on the phone anymore: back to the hours I typed.
    func forgetLost() {
        for id in CalendarMirror.lostSchedules(calendars: calendars, prefs: prefs) { prefs.usedAs[id] = nil }
    }

    private func latestPlan(_ link: CalendarMirror.Link, store: ItemStore) -> Item? {
        store.items.last { ($0.id == link.planId || $0.seriesId == link.planId) && $0.deletedAt == nil }
    }

    private func replace(_ link: CalendarMirror.Link, with new: CalendarMirror.Link) {
        prefs.links = prefs.links.map { $0 == link ? new : $0 }
    }

    private static func hex(_ color: CGColor?) -> UInt32 {
        guard let color, let rgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let parts = rgb.components, parts.count >= 3 else { return 0x8E8E93 }
        func byte(_ value: CGFloat) -> UInt32 { UInt32(max(0, min(255, (value * 255).rounded()))) }
        return byte(parts[0]) << 16 | byte(parts[1]) << 8 | byte(parts[2])
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(prefs), forKey: Self.prefsKey)
    }

    /// Signed out: the next person picks their own calendars.
    func reset() {
        UserDefaults.standard.removeObject(forKey: Self.prefsKey)
        prefs = CalendarMirror.Prefs()
    }
}
