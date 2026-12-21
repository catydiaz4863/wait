import Foundation

/// The phone's calendars alongside my items: stand-in plans that are never saved.
/// Nothing in test mode (a separate copy of wait. shouldn't show my real life).
extension ItemStore {
    private var phone: CalendarService { CalendarService.shared }

    /// Calendar events to show (Home, the calendar, Up next).
    var phoneEvents: [Item] {
        guard !isTesting else { return [] }
        return CalendarMirror.items(phone.events, calendars: phone.calendars, prefs: phone.prefs,
                                    schedules: schedules, mine: items, calendar: .current)
    }

    /// Calendar events that count as busy (timed, not marked free, not all-day).
    var phoneBusy: [Item] {
        guard !isTesting else { return [] }
        return CalendarMirror.busyItems(phone.events, calendars: phone.calendars, prefs: phone.prefs,
                                        schedules: schedules, mine: items, calendar: .current)
    }

    /// Calendar events wait. lets me know about (calendars I set to "wait." in Settings),
    /// with their own alert times: stand-in id → minutes before (empty: my usual).
    var phoneAlerts: [String: [Int]] {
        guard !isTesting else { return [:] }
        return CalendarMirror.alerts(phone.events, prefs: phone.prefs)
    }

    /// What the chat may see: titles and times only (no place, no notes), for the next
    /// two weeks, and only when I said it can. Marked read only so it doesn't try to change them.
    var phoneEventsForChat: [Item] {
        guard phone.prefs.chatSees else { return [] }
        let horizon = Date().addingTimeInterval(14 * 24 * 3600)
        return phoneEvents.compactMap { event in
            guard let start = event.startAt, start < horizon else { return nil }
            var shared = event
            shared.title = event.title + " (in my calendar, read only)"
            shared.location = nil
            return shared
        }
    }

    /// Plans I made from calendar events whose event changed or went away.
    var phoneChanges: [CalendarMirror.Change] {
        guard !isTesting, phone.hasAccess else { return [] }
        return CalendarMirror.changes(phone.events, calendars: phone.calendars, prefs: phone.prefs, mine: items,
                                      now: Date(), readUntil: phone.readUntil)
    }

    /// My schedules, minus the days whose hours come from a linked calendar's events
    /// (so they don't show twice). Days that calendar has nothing on keep the hours I typed.
    var typedSchedules: [Schedule] {
        // Can't see the calendar, or the linked one is gone: the hours I typed count again.
        guard !isTesting, phone.hasAccess else { return schedules }
        var prefs = phone.prefs
        for id in CalendarMirror.lostSchedules(calendars: phone.calendars, prefs: prefs) { prefs.usedAs[id] = nil }
        return CalendarMirror.typed(schedules, prefs: prefs, events: phone.events, calendars: phone.calendars,
                                    calendar: .current)
    }
}
