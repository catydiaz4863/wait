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

    /// My schedules, minus the ones whose hours come from a calendar now (so they don't show twice).
    var typedSchedules: [Schedule] {
        isTesting ? schedules : CalendarMirror.typed(schedules, prefs: phone.prefs)
    }
}
