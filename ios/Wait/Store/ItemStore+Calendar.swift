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

    /// My schedules, minus the ones whose hours come from a calendar now (so they don't show twice).
    var typedSchedules: [Schedule] {
        isTesting ? schedules : CalendarMirror.typed(schedules, prefs: phone.prefs)
    }
}
