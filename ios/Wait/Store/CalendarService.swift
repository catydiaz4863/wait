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
            declined: me?.participantStatus == .declined)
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
